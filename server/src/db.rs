//! Úložiště záznamů. Všechny druhy záznamů leží v jedné tabulce a každá přijatá
//! změna dostane vyšší číslo revize. Klient si pamatuje poslední revizi, kterou viděl,
//! a příště si řekne jen o novější.

use std::path::Path;

use rusqlite::{Connection, OptionalExtension, params};
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};

/// Kolik změn nejvýš vrátí jedna odpověď. Zbytek si klient vyžádá dalším dotazem.
pub const STRANKA: usize = 500;
const MAX_DATA: usize = 256 * 1024;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Druh {
    /// Typ bloku (autor, dílo, …) a jeho vlastní pole.
    Typ,
    Blok,
    /// Vazba nadblok → podblok.
    Vazba,
    /// Soubor, fotky, odkaz nebo poznámka u jednoho či více bloků.
    Zdroj,
    Nastaveni,
}

impl Druh {
    fn jako_text(self) -> &'static str {
        match self {
            Druh::Typ => "typ",
            Druh::Blok => "blok",
            Druh::Vazba => "vazba",
            Druh::Zdroj => "zdroj",
            Druh::Nastaveni => "nastaveni",
        }
    }

    fn z_textu(text: &str) -> Option<Self> {
        serde_json::from_value(Value::String(text.to_owned())).ok()
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Zaznam {
    pub druh: Druh,
    pub id: String,
    pub data: Map<String, Value>,
    /// Čas poslední úpravy na zařízení, v milisekundách od roku 1970.
    pub upraveno: i64,
    #[serde(default)]
    pub smazano: bool,
}

#[derive(Debug, Serialize)]
pub struct Zmeny {
    pub rev: i64,
    pub zmeny: Vec<Zaznam>,
    /// Server má další změny, klient se má zeptat znovu od `rev`.
    pub dalsi: bool,
}

pub fn over(zaznam: &Zaznam) -> Result<(), String> {
    let id = &zaznam.id;
    if id.is_empty() || id.len() > 100 || !id.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_') {
        return Err(format!("neplatné id záznamu: {:?}", id.chars().take(80).collect::<String>()));
    }
    let velikost = serde_json::to_string(&zaznam.data).map_or(usize::MAX, |s| s.len());
    if velikost > MAX_DATA {
        return Err(format!("záznam {id} je příliš velký ({velikost} B)"));
    }
    Ok(())
}

pub struct Db {
    spojeni: Connection,
}

impl Db {
    pub fn otevri(cesta: &Path) -> anyhow::Result<Self> {
        Self::priprav(Connection::open(cesta)?)
    }

    pub fn v_pameti() -> anyhow::Result<Self> {
        Self::priprav(Connection::open_in_memory()?)
    }

    fn priprav(spojeni: Connection) -> anyhow::Result<Self> {
        spojeni.pragma_update(None, "journal_mode", "WAL")?;
        spojeni.execute_batch(
            "CREATE TABLE IF NOT EXISTS zaznam (
                druh     TEXT    NOT NULL,
                id       TEXT    NOT NULL,
                data     TEXT    NOT NULL,
                upraveno INTEGER NOT NULL,
                smazano  INTEGER NOT NULL,
                rev      INTEGER NOT NULL,
                PRIMARY KEY (druh, id)
            ) WITHOUT ROWID;
            CREATE UNIQUE INDEX IF NOT EXISTS zaznam_rev ON zaznam (rev);",
        )?;
        Ok(Self { spojeni })
    }

    /// Uloží změny z klienta a vrátí vše novější než `od`.
    ///
    /// Při střetu vyhrává později upravená verze. Čas z budoucnosti se zkrátí na `ted`,
    /// aby zařízení se špatně nastavenými hodinami nezablokovalo pozdější úpravy.
    pub fn synchronizuj(&mut self, od: i64, prichozi: &[Zaznam], ted: i64) -> anyhow::Result<Zmeny> {
        let tx = self.spojeni.transaction()?;
        let mut rev: i64 = tx.query_row("SELECT COALESCE(MAX(rev), 0) FROM zaznam", [], |r| r.get(0))?;
        // Klient zná vyšší revizi než server (třeba po obnově ze zálohy): pošli mu všechno.
        let od = if od > rev { 0 } else { od };

        for z in prichozi {
            let upraveno = z.upraveno.min(ted);
            let ulozeno: Option<i64> = tx
                .query_row(
                    "SELECT upraveno FROM zaznam WHERE druh = ?1 AND id = ?2",
                    params![z.druh.jako_text(), z.id],
                    |r| r.get(0),
                )
                .optional()?;
            if ulozeno.is_some_and(|u| u >= upraveno) {
                continue;
            }
            rev += 1;
            tx.execute(
                "INSERT INTO zaznam (druh, id, data, upraveno, smazano, rev)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6)
                 ON CONFLICT (druh, id) DO UPDATE SET
                    data = excluded.data, upraveno = excluded.upraveno,
                    smazano = excluded.smazano, rev = excluded.rev",
                params![z.druh.jako_text(), z.id, serde_json::to_string(&z.data)?, upraveno, z.smazano, rev],
            )?;
        }

        let mut zmeny = Vec::new();
        let mut posledni = od;
        let mut dalsi = false;
        {
            let mut dotaz = tx.prepare(
                "SELECT druh, id, data, upraveno, smazano, rev FROM zaznam
                 WHERE rev > ?1 ORDER BY rev LIMIT ?2",
            )?;
            let mut radky = dotaz.query(params![od, STRANKA as i64 + 1])?;
            while let Some(r) = radky.next()? {
                if zmeny.len() == STRANKA {
                    dalsi = true;
                    break;
                }
                let druh: String = r.get(0)?;
                let data: String = r.get(2)?;
                zmeny.push(Zaznam {
                    druh: Druh::z_textu(&druh).ok_or_else(|| anyhow::anyhow!("neznámý druh {druh}"))?,
                    id: r.get(1)?,
                    data: serde_json::from_str(&data)?,
                    upraveno: r.get(3)?,
                    smazano: r.get(4)?,
                });
                posledni = r.get(5)?;
            }
        }
        tx.commit()?;
        Ok(Zmeny { rev: posledni, zmeny, dalsi })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn blok(id: &str, nazev: &str, upraveno: i64) -> Zaznam {
        let Value::Object(data) = json!({ "nazev": nazev }) else { unreachable!() };
        Zaznam { druh: Druh::Blok, id: id.into(), data, upraveno, smazano: false }
    }

    const TED: i64 = 1_000_000;

    #[test]
    fn druhe_zarizeni_dostane_zmeny_jen_jednou() {
        let mut db = Db::v_pameti().unwrap();
        db.synchronizuj(0, &[blok("maj", "Máj", 10)], TED).unwrap();
        let a = db.synchronizuj(0, &[], TED).unwrap();
        assert_eq!(a.zmeny.len(), 1);
        assert!(db.synchronizuj(a.rev, &[], TED).unwrap().zmeny.is_empty());
    }

    #[test]
    fn vyhrava_pozdejsi_uprava_bez_ohledu_na_poradi() {
        let mut db = Db::v_pameti().unwrap();
        db.synchronizuj(0, &[blok("a", "novější", 20)], TED).unwrap();
        let z = db.synchronizuj(0, &[blok("a", "starší", 10)], TED).unwrap();
        assert_eq!(z.zmeny[0].data["nazev"], "novější");
    }

    #[test]
    fn smazani_se_rozsiri_a_starsi_uprava_ho_neozivi() {
        let mut db = Db::v_pameti().unwrap();
        let prvni = db.synchronizuj(0, &[blok("a", "A", 10)], TED).unwrap();
        let smazany = Zaznam { smazano: true, ..blok("a", "A", 20) };
        let z = db.synchronizuj(prvni.rev, &[smazany], TED).unwrap();
        assert!(z.zmeny[0].smazano);
        let z = db.synchronizuj(0, &[blok("a", "A", 15)], TED).unwrap();
        assert!(z.zmeny[0].smazano);
    }

    #[test]
    fn hodiny_z_budoucnosti_nezablokuji_dalsi_upravy() {
        let mut db = Db::v_pameti().unwrap();
        db.synchronizuj(0, &[blok("a", "z budoucnosti", TED * 9)], TED).unwrap();
        let z = db.synchronizuj(0, &[blok("a", "oprava", TED + 5)], TED + 5).unwrap();
        assert_eq!(z.zmeny[0].data["nazev"], "oprava");
    }

    #[test]
    fn dlouhy_seznam_prijde_po_strankach_cely() {
        let mut db = Db::v_pameti().unwrap();
        let vse: Vec<_> = (0..STRANKA * 2 + 3).map(|i| blok(&format!("b{i}"), "x", 1)).collect();
        db.synchronizuj(0, &vse, TED).unwrap();
        let (mut od, mut celkem) = (0, 0);
        loop {
            let z = db.synchronizuj(od, &[], TED).unwrap();
            celkem += z.zmeny.len();
            od = z.rev;
            if !z.dalsi {
                break;
            }
        }
        assert_eq!(celkem, vse.len());
    }

    #[test]
    fn klient_s_vyssi_revizi_dostane_vse() {
        let mut db = Db::v_pameti().unwrap();
        db.synchronizuj(0, &[blok("a", "A", 1)], TED).unwrap();
        assert_eq!(db.synchronizuj(999, &[], TED).unwrap().zmeny.len(), 1);
    }

    #[test]
    fn neplatne_id_neprojde() {
        assert!(over(&blok("../x", "x", 1)).is_err());
        assert!(over(&blok("", "x", 1)).is_err());
        assert!(over(&blok("0b1c-_Z", "x", 1)).is_ok());
    }
}
