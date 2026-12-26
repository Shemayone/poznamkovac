//! Volné e-knihy z Městské knihovny v Praze.
//!
//! Seznam e-knih knihovna zveřejňuje protokolem OAI-PMH (sada `ebook`) a u každého titulu
//! uvádí v poli 856 adresu souboru, kterou její katalog nabízí komukoli bez přihlášení.
//! Protokol neumí hledat, proto si server seznam jednou za čas stáhne a hledá v něm sám.
//! Soubory se stahují po jednom, až když si o ně uživatel řekne.

use std::collections::HashSet;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, RwLock};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use anyhow::{Context, bail, ensure};
use reqwest::Url;
use serde::{Deserialize, Serialize};

use crate::epub;
use crate::z3950::{jmeno_dopredu, ocisti};

const ZDROJ: &str = "Městská knihovna v Praze";
const OAI: &str = "https://web2.mlp.cz/cgi/oai";
/// Jediné servery, ze kterých se smí stahovat, a to i po přesměrování.
const POVOLENE: &[&str] = &["web2.mlp.cz"];

const NEJVIC_SOUBOR: usize = 100 * 1024 * 1024;
const NEJVIC_STRANKA: usize = 16 * 1024 * 1024;
const NEJVIC_STRANEK: usize = 500;
const NEJVIC_NALEZENYCH: usize = 5;
const PLATNOST: u64 = 14 * 24 * 3600;
const PO_CHYBE: u64 = 3600;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
struct Titul {
    id: String,
    nazev: String,
    autori: Vec<String>,
    /// Adresa souboru. Chybí, když knihovna EPUB nenabízí, nebo jen registrovaným čtenářům.
    epub: Option<String>,
}

#[derive(Default, Serialize, Deserialize)]
struct Seznam {
    /// Kdy se seznam stáhl celý. Nula znamená, že je zatím neúplný.
    stazeno: u64,
    tituly: Vec<Titul>,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct Ekniha {
    pub id: String,
    pub nazev: String,
    pub autori: Vec<String>,
    pub zdroj: &'static str,
    /// Stránka titulu v katalogu knihovny.
    pub stranka: String,
    pub ke_stazeni: bool,
    /// Název i autor sedí. Jinak je to jen podobný titul.
    pub presna: bool,
}

#[derive(Debug, Default, Serialize)]
pub struct Nalezene {
    pub eknihy: Vec<Ekniha>,
    /// Seznam se právě poprvé stahuje, takže kniha v něm ještě nemusí být.
    pub pripravuje_se: bool,
    /// Seznam není a teď se ho nedaří stáhnout.
    pub nedostupne: bool,
}

#[derive(Debug)]
pub struct Stazena {
    pub data: Vec<u8>,
    pub soubor: String,
    pub zdroj: &'static str,
    pub stranka: String,
    pub licence: String,
}

pub struct Eknihy {
    klient: reqwest::Client,
    smi: fn(&Url) -> bool,
    ulozeni: PathBuf,
    seznam: RwLock<Arc<Seznam>>,
    bezi: AtomicBool,
    posledni_chyba: AtomicU64,
}

impl Eknihy {
    /// `ulozeni` je soubor, ve kterém si server pamatuje seznam i po restartu.
    pub fn nove(ulozeni: PathBuf) -> anyhow::Result<Self> {
        Self::s_pravidlem(ulozeni, povolena)
    }

    fn s_pravidlem(ulozeni: PathBuf, smi: fn(&Url) -> bool) -> anyhow::Result<Self> {
        let presmerovani = reqwest::redirect::Policy::custom(move |pokus| {
            if pokus.previous().len() > 5 {
                pokus.error("příliš mnoho přesměrování")
            } else if smi(pokus.url()) {
                pokus.follow()
            } else {
                pokus.error("přesměrování na nepovolenou adresu")
            }
        });
        let klient = reqwest::Client::builder()
            .user_agent("Poznamkovac/0.1 (+https://github.com/Shemayone/poznamkovac)")
            .connect_timeout(Duration::from_secs(10))
            .timeout(Duration::from_secs(90))
            .redirect(presmerovani)
            .build()?;
        // Poškozený soubor nevadí, seznam se prostě stáhne znovu.
        let seznam = std::fs::read(&ulozeni).ok().and_then(|b| serde_json::from_slice(&b).ok()).unwrap_or_default();
        Ok(Self {
            klient,
            smi,
            ulozeni,
            seznam: RwLock::new(Arc::new(seznam)),
            bezi: AtomicBool::new(false),
            posledni_chyba: AtomicU64::new(0),
        })
    }

    fn seznam(&self) -> Arc<Seznam> {
        self.seznam.read().unwrap_or_else(|e| e.into_inner()).clone()
    }

    fn vymen(&self, novy: Seznam) {
        *self.seznam.write().unwrap_or_else(|e| e.into_inner()) = Arc::new(novy);
    }

    /// Když seznam chybí nebo je starý, začne ho na pozadí stahovat.
    pub fn obnov_na_pozadi(self: &Arc<Self>) {
        let cerstve = |cas: u64, doba: u64| cas > 0 && ted().saturating_sub(cas) < doba;
        if cerstve(self.seznam().stazeno, PLATNOST)
            || cerstve(self.posledni_chyba.load(Ordering::Relaxed), PO_CHYBE)
            || self.bezi.swap(true, Ordering::AcqRel)
        {
            return;
        }
        let ja = self.clone();
        tokio::spawn(async move {
            match ja.stahni_seznam(NEJVIC_STRANEK).await {
                Ok(()) => tracing::info!("seznam e-knih: {} titulů", ja.seznam().tituly.len()),
                Err(e) => {
                    tracing::warn!("seznam e-knih: {e:#}");
                    ja.posledni_chyba.store(ted(), Ordering::Relaxed);
                }
            }
            ja.bezi.store(false, Ordering::Release);
        });
    }

    /// Stáhne seznam e-knih, nejvýš `stranek` po stu titulech. Úplný seznam si uloží.
    pub async fn stahni_seznam(&self, stranek: usize) -> anyhow::Result<()> {
        let mut tituly = Vec::new();
        let mut parametry = vec![("metadataPrefix", "marc21".to_owned()), ("set", "ebook".to_owned())];
        for _ in 0..stranek {
            let adresa = Url::parse_with_params(
                OAI,
                [("verb", "ListRecords".to_owned())].into_iter().chain(parametry.drain(..)),
            )?;
            let xml = match self.stahni(adresa.clone(), NEJVIC_STRANKA).await {
                Ok(x) => x,
                Err(e) => {
                    tracing::info!("seznam e-knih, druhý pokus: {e:#}");
                    tokio::time::sleep(Duration::from_secs(10)).await;
                    self.stahni(adresa, NEJVIC_STRANKA).await?
                }
            };
            let (nove, dalsi) = cti_seznam(std::str::from_utf8(&xml)?)?;
            tituly.extend(nove);
            let Some(dalsi) = dalsi else {
                ensure!(!tituly.is_empty(), "knihovna vrátila prázdný seznam");
                let seznam = Seznam { stazeno: ted(), tituly };
                let cast = self.ulozeni.with_extension("cast");
                tokio::fs::write(&cast, serde_json::to_vec(&seznam)?).await?;
                tokio::fs::rename(&cast, &self.ulozeni).await?;
                self.vymen(seznam);
                return Ok(());
            };
            // Napoprvé se dá hledat už v tom, co dorazilo. Starší úplný seznam ale zůstává do konce.
            if self.seznam().stazeno == 0 {
                self.vymen(Seznam { stazeno: 0, tituly: tituly.clone() });
            }
            parametry.push(("resumptionToken", dalsi));
            tokio::time::sleep(Duration::from_secs(1)).await;
        }
        Ok(())
    }

    pub fn hledej(&self, nazev: &str, autor: &str) -> Nalezene {
        let seznam = self.seznam();
        let bezi = self.bezi.load(Ordering::Acquire);
        let hledana = Hledana::nova(nazev, autor);
        let mut nalezene: Vec<(u8, &Titul)> =
            seznam.tituly.iter().filter_map(|t| Some((hledana.shoda(t)?, t))).collect();
        // Novější vydání mají vyšší číslo a bývají lépe zpracovaná.
        nalezene
            .sort_by_key(|(shoda, t)| (*shoda, t.epub.is_none(), std::cmp::Reverse(t.id.parse::<u64>().unwrap_or(0))));
        // Starší vydání téhož titulu by jen pletlo.
        let mut videne = HashSet::new();
        nalezene.retain(|(_, t)| videne.insert((slova(&t.nazev), slova(&t.autori.join(" ")))));
        Nalezene {
            eknihy: nalezene.into_iter().take(NEJVIC_NALEZENYCH).map(|(shoda, t)| t.ven(shoda == 0)).collect(),
            pripravuje_se: bezi && seznam.stazeno == 0,
            nedostupne: !bezi && seznam.tituly.is_empty(),
        }
    }

    /// Stáhne e-knihu ze seznamu. `None`, když v něm není nebo ji knihovna nedává volně.
    pub async fn stahni_knihu(&self, id: &str) -> anyhow::Result<Option<Stazena>> {
        let seznam = self.seznam();
        let Some((titul, adresa)) =
            seznam.tituly.iter().find(|t| t.id == id).and_then(|t| Some((t, t.epub.as_deref()?)))
        else {
            return Ok(None);
        };
        let data = self.stahni(Url::parse(adresa)?, NEJVIC_SOUBOR).await?;
        let (data, licence) = tokio::task::spawn_blocking(move || {
            let licence = epub::over(&data)?;
            anyhow::Ok((data, licence))
        })
        .await??;
        let nazev: String = titul.nazev.chars().map(|c| if r#"/\:*?"<>|"#.contains(c) { ' ' } else { c }).collect();
        let nazev = nazev.split_whitespace().collect::<Vec<_>>().join(" ").chars().take(100).collect::<String>();
        Ok(Some(Stazena { data, soubor: format!("{nazev}.epub"), zdroj: ZDROJ, stranka: titul.stranka(), licence }))
    }

    async fn stahni(&self, adresa: Url, nejvic: usize) -> anyhow::Result<Vec<u8>> {
        ensure!((self.smi)(&adresa), "nepovolená adresa {adresa}");
        let mut odpoved = self.klient.get(adresa).send().await?.error_for_status()?;
        let mut data = Vec::new();
        while let Some(kus) = odpoved.chunk().await? {
            ensure!(data.len() + kus.len() <= nejvic, "odpověď je větší než {nejvic} B");
            data.extend_from_slice(&kus);
        }
        Ok(data)
    }
}

fn ted() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_secs())
}

fn povolena(u: &Url) -> bool {
    u.scheme() == "https"
        && u.host_str().is_some_and(|h| POVOLENE.contains(&h))
        && u.port().is_none()
        && u.username().is_empty()
        && u.password().is_none()
}

impl Titul {
    fn stranka(&self) -> String {
        format!("https://www.mlp.cz/katalog/titul/{}", self.id)
    }

    fn ven(&self, presna: bool) -> Ekniha {
        Ekniha {
            id: self.id.clone(),
            nazev: self.nazev.clone(),
            autori: self.autori.clone(),
            zdroj: ZDROJ,
            stranka: self.stranka(),
            ke_stazeni: self.epub.is_some(),
            presna,
        }
    }
}

// ------------------------------------------------------------------ OAI-PMH

/// Rozebere jednu odpověď: tituly a značka, se kterou se žádá o další stránku.
fn cti_seznam(xml: &str) -> anyhow::Result<(Vec<Titul>, Option<String>)> {
    let dokument = roxmltree::Document::parse(xml)?;
    let prvky = |jmeno: &'static str| dokument.descendants().filter(move |n| n.tag_name().name() == jmeno);
    if let Some(e) = prvky("error").next() {
        bail!("OAI-PMH: {} {}", e.attribute("code").unwrap_or_default(), e.text().unwrap_or_default());
    }
    prvky("ListRecords").next().context("odpověď není seznam záznamů")?;
    let tituly = prvky("record").filter(|n| n.attribute("type") == Some("Bibliographic")).filter_map(titul).collect();
    let dalsi = prvky("resumptionToken").next().and_then(|n| n.text()).map(str::trim).filter(|t| !t.is_empty());
    Ok((tituly, dalsi.map(str::to_owned)))
}

fn titul(zaznam: roxmltree::Node) -> Option<Titul> {
    let id = zaznam.children().find(|n| n.attribute("tag") == Some("001"))?.text()?.trim();
    if id.is_empty() || !id.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    let pole = |cislo: &'static str| zaznam.children().filter(move |n| n.attribute("tag") == Some(cislo));
    fn podpole<'a>(pole: roxmltree::Node<'a, 'a>, kody: &'static str) -> impl Iterator<Item = &'a str> {
        pole.children()
            .filter(move |n| n.attribute("code").is_some_and(|k| kody.contains(k)))
            .filter_map(|n| Some(n.text()?.trim()))
            .filter(|t| !t.is_empty())
    }

    let p245 = pole("245").next()?;
    let hlavni = podpole(p245, "anp").map(ocisti).collect::<Vec<_>>().join(" ");
    let nazev = [Some(hlavni), podpole(p245, "b").next().map(ocisti)].into_iter().flatten().collect::<Vec<_>>();
    let mut autori: Vec<String> = Vec::new();
    for (p, hlavni) in pole("100").map(|p| (p, true)).chain(pole("700").map(|p| (p, false))) {
        let role: Vec<_> = podpole(p, "4").collect();
        if (role.contains(&"aut") || hlavni && role.is_empty())
            && let Some(jmeno) = podpole(p, "a").next().map(jmeno_dopredu)
            && !autori.contains(&jmeno)
        {
            autori.push(jmeno);
        }
    }
    let odkazy: Vec<_> = pole("856").collect();
    // Bez jediného odkazu titul knihovna už nenabízí.
    odkazy.first()?;
    let epub = odkazy
        .iter()
        .filter(|p| podpole(**p, "q").any(|q| q.eq_ignore_ascii_case("epub")))
        .flat_map(|p| podpole(*p, "u"))
        .find(|u| Url::parse(u).is_ok_and(|u| povolena(&u)));
    let nazev = nazev.join(": ");
    (!nazev.is_empty()).then(|| Titul { id: id.to_owned(), nazev, autori, epub: epub.map(str::to_owned) })
}

// ------------------------------------------------------------------- hledání

struct Hledana {
    hlavni: Vec<String>,
    cely: Vec<String>,
    autor: Vec<String>,
}

impl Hledana {
    fn nova(nazev: &str, autor: &str) -> Self {
        Self { hlavni: slova(hlavni_nazev(nazev)), cely: slova(nazev), autor: slova(autor) }
    }

    /// 0 je stejná kniha, 1 a 2 podobný titul stejného autora, `None` něco jiného.
    fn shoda(&self, t: &Titul) -> Option<u8> {
        if self.hlavni.is_empty() {
            return None;
        }
        // Porovnává se příjmení, křestní jména bývají zkrácená (K. J. Erben).
        let autor = t.autori.iter().filter_map(|a| slova(a).pop()).any(|p| self.autor.contains(&p));
        if !autor && !self.autor.is_empty() && !t.autori.is_empty() {
            return None;
        }
        let (hlavni, cely) = (slova(hlavni_nazev(&t.nazev)), slova(&t.nazev));
        if self.hlavni == hlavni || self.cely == cely {
            // Když autora zná jen jedna strana, může jít o jinou knihu stejného jména.
            Some(if autor || self.autor.is_empty() && t.autori.is_empty() { 0 } else { 1 })
        } else if !autor {
            None
        } else if cely.starts_with(&self.hlavni) || !hlavni.is_empty() && self.cely.starts_with(&hlavni) {
            Some(1)
        } else {
            self.hlavni.iter().all(|s| cely.contains(s)).then_some(2)
        }
    }
}

/// Název bez podnázvu, tedy „Máj“ z „Máj: báseň“.
fn hlavni_nazev(nazev: &str) -> &str {
    nazev.split([':', '/']).find(|c| !c.trim().is_empty()).unwrap_or(nazev)
}

/// Slova malými písmeny a bez háčků a čárek.
fn slova(text: &str) -> Vec<String> {
    let zaklad = |c: char| match c {
        'á' | 'ä' => 'a',
        'č' => 'c',
        'ď' => 'd',
        'é' | 'ě' | 'ë' => 'e',
        'í' => 'i',
        'ľ' | 'ĺ' => 'l',
        'ň' => 'n',
        'ó' | 'ö' | 'ô' | 'ő' => 'o',
        'ř' | 'ŕ' => 'r',
        'š' => 's',
        'ť' => 't',
        'ú' | 'ů' | 'ü' | 'ű' => 'u',
        'ý' => 'y',
        'ž' => 'z',
        c => c,
    };
    let text: String = text.to_lowercase().chars().map(zaklad).collect();
    text.split(|c: char| !c.is_alphanumeric()).filter(|s| !s.is_empty()).map(str::to_owned).collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::{Read, Write};
    use std::net::TcpListener;

    fn zaznam(id: &str, pole: &str) -> String {
        format!(
            r#"<record><header><identifier>oai:www.mlp.cz:{id}</identifier></header><metadata>
            <marc:record xmlns:marc="http://www.loc.gov/MARC21/slim" type="Bibliographic">
            <marc:controlfield tag="001">{id}</marc:controlfield>{pole}</marc:record></metadata></record>"#
        )
    }

    fn pole(cislo: &str, podpole: &[(&str, &str)]) -> String {
        let vnitrek: String =
            podpole.iter().map(|(k, t)| format!(r#"<marc:subfield code="{k}">{t}</marc:subfield>"#)).collect();
        format!(r#"<marc:datafield tag="{cislo}" ind1=" " ind2=" ">{vnitrek}</marc:datafield>"#)
    }

    fn odpoved(zaznamy: &str, konec: &str) -> String {
        format!(
            r#"<?xml version="1.0" encoding="UTF-8" ?><OAI-PMH xmlns="http://www.openarchives.org/OAI/2.0/">
            <ListRecords>{zaznamy}{konec}</ListRecords></OAI-PMH>"#
        )
    }

    const PARTA: &str = "https://web2.mlp.cz/koweb/00/03/34/75/24/prvni_parta.epub";

    #[test]
    fn seznam_z_oai() {
        let parta = [
            pole("100", &[("a", "Čapek, Karel,"), ("d", "1890-1938"), ("4", "aut")]),
            pole("245", &[("a", "První parta /"), ("c", "Karel Čapek")]),
            pole("700", &[("a", "Novák, Jan"), ("4", "edt")]),
            pole("856", &[("u", "http://search.mlp.cz/searchMKP.jsp?key=1"), ("y", "Odkaz na plný text")]),
            pole("856", &[("q", "pdf"), ("u", "https://web2.mlp.cz/koweb/prvni_parta.pdf")]),
            pole("856", &[("q", "epub"), ("u", PARTA), ("y", "Plný text")]),
        ];
        let vinnetou = [
            pole("245", &[("a", "Vinnetou."), ("n", "II /")]),
            pole(
                "856",
                &[("u", "http://ebookcentral.proquest.com/x"), ("y", "Plný text - pro registrované uživatele")],
            ),
        ];
        let stazene = pole("245", &[("a", "Už není v nabídce")]);
        let xml = odpoved(
            &(zaznam("3347524", &parta.concat()) + &zaznam("4352753", &vinnetou.concat()) + &zaznam("1", &stazene)),
            r#"<resumptionToken cursor="0">6165651</resumptionToken>"#,
        );
        let (t, dalsi) = cti_seznam(&xml).unwrap();
        assert_eq!(dalsi.as_deref(), Some("6165651"));
        assert_eq!(
            t[0],
            Titul {
                id: "3347524".into(),
                nazev: "První parta".into(),
                autori: vec!["Karel Čapek".into()],
                epub: Some(PARTA.into())
            }
        );
        assert_eq!((t[1].nazev.as_str(), &t[1].epub), ("Vinnetou. II", &None));
        assert_eq!(t.len(), 2);
        assert_eq!(cti_seznam(&odpoved("", "<resumptionToken/>")).unwrap(), (vec![], None));
    }

    #[test]
    fn chyba_z_oai_neni_prazdny_seznam() {
        let e = cti_seznam(r#"<OAI-PMH><error code="badResumptionToken">vypršel</error></OAI-PMH>"#).unwrap_err();
        assert!(e.to_string().contains("badResumptionToken"));
        assert!(cti_seznam("<html><body>Odstávka</body></html>").is_err());
        assert!(cti_seznam("Odstávka").is_err());
    }

    #[test]
    fn cizi_adresa_neprojde() {
        for spatna in [
            "http://web2.mlp.cz/a.epub",
            "https://mlp.cz/a.epub",
            "https://web2.mlp.cz.utocnik.cz/a.epub",
            "https://web2.mlp.cz@utocnik.cz/a.epub",
            "https://jmeno@web2.mlp.cz/a.epub",
            "https://web2.mlp.cz:8443/a.epub",
            "https://127.0.0.1/a.epub",
            "file:///etc/passwd",
        ] {
            assert!(!povolena(&Url::parse(spatna).unwrap()), "{spatna}");
            let xml = odpoved(
                &zaznam("5", &(pole("245", &[("a", "X")]) + &pole("856", &[("q", "epub"), ("u", spatna)]))),
                "",
            );
            assert_eq!(cti_seznam(&xml).unwrap().0[0].epub, None, "{spatna}");
        }
        assert!(povolena(&Url::parse(PARTA).unwrap()));
    }

    fn t(id: &str, nazev: &str, autor: &str) -> Titul {
        let autori = if autor.is_empty() { vec![] } else { vec![autor.to_owned()] };
        Titul { id: id.into(), nazev: nazev.into(), autori, epub: Some(PARTA.into()) }
    }

    fn eknihy(slozka: &tempfile::TempDir, tituly: Vec<Titul>, smi: fn(&Url) -> bool) -> Eknihy {
        let e = Eknihy::s_pravidlem(slozka.path().join("eknihy.json"), smi).unwrap();
        e.vymen(Seznam { stazeno: ted(), tituly });
        e
    }

    #[test]
    fn hledani_pozna_stejnou_a_podobnou_knihu() {
        let s = tempfile::tempdir().unwrap();
        let mut bez_souboru = t("9", "Máj", "Karel Hynek Mácha");
        bez_souboru.epub = None;
        let e = eknihy(
            &s,
            vec![
                t("1", "Máj", "Karel Hynek Mácha"),
                t("2", "Máj", "Karel Hynek Mácha"),
                bez_souboru,
                t("3", "Máj", "Josef Uher"),
                t("4", "Povídky malostranské", "Jan Neruda"),
                t("5", "Osudy dobrého vojáka Švejka I.–II.", "Jaroslav Hašek"),
                t("6", "Kytice", "Karel Jaromír Erben"),
                t("7", "Gilgameš", ""),
            ],
            povolena,
        );
        let najdi = |n, a| e.hledej(n, a).eknihy.into_iter().map(|k| (k.id, k.presna)).collect::<Vec<_>>();
        let ano = |id: &str| (id.to_owned(), true);
        assert_eq!(najdi("Máj: báseň", "K. H. Mácha"), [ano("2")]);
        assert_eq!(najdi("KYTICE", "Erben, Karel Jaromír"), [ano("6")]);
        assert_eq!(najdi("Osudy dobrého vojáka Švejka", "Jaroslav Hašek"), [("5".to_owned(), false)]);
        assert_eq!(najdi("Povídky", "Jan Neruda"), [("4".to_owned(), false)]);
        assert_eq!(najdi("Gilgameš", ""), [ano("7")]);
        assert_eq!(najdi("Gilgameš", "Kdokoli"), [("7".to_owned(), false)]);
        assert_eq!(najdi("Kytice", ""), [("6".to_owned(), false)]);
        assert_eq!(najdi("Povídky", ""), []);
        assert_eq!(najdi("Babička", "Božena Němcová"), []);
        assert_eq!(najdi("", "Jan Neruda"), []);
    }

    #[test]
    fn seznam_prezije_restart() {
        let s = tempfile::tempdir().unwrap();
        let cesta = s.path().join("eknihy.json");
        assert!(Eknihy::nove(cesta.clone()).unwrap().hledej("Máj", "").nedostupne);
        std::fs::write(&cesta, serde_json::to_vec(&Seznam { stazeno: 1, tituly: vec![t("1", "Máj", "")] }).unwrap())
            .unwrap();
        assert_eq!(Eknihy::nove(cesta.clone()).unwrap().hledej("Máj", "").eknihy.len(), 1);
        std::fs::write(&cesta, "{poškozené").unwrap();
        assert!(Eknihy::nove(cesta).is_ok());
    }

    /// Místní server, který na každý dotaz odpoví stejně.
    fn mistni(odpoved: impl Fn(u16) -> Vec<u8> + Send + 'static) -> String {
        let l = TcpListener::bind("127.0.0.1:0").unwrap();
        let port = l.local_addr().unwrap().port();
        std::thread::spawn(move || {
            for s in l.incoming() {
                let mut s = s.unwrap();
                let _ = s.read(&mut [0; 4096]);
                let _ = s.write_all(&odpoved(port));
            }
        });
        format!("http://127.0.0.1:{port}/kniha.epub")
    }

    fn jen_mistni(u: &Url) -> bool {
        u.host_str() == Some("127.0.0.1")
    }

    async fn stahni_z(adresa: String) -> anyhow::Result<Option<Stazena>> {
        let s = tempfile::tempdir().unwrap();
        let mut titul = t("1", "Máj: báseň?", "");
        titul.epub = Some(adresa);
        eknihy(&s, vec![titul], jen_mistni).stahni_knihu("1").await
    }

    fn http(telo: &[u8]) -> Vec<u8> {
        [format!("HTTP/1.1 200 OK\r\ncontent-length: {}\r\n\r\n", telo.len()).as_bytes(), telo].concat()
    }

    #[tokio::test]
    async fn stahne_jen_skutecny_epub() {
        let epub = epub::tests::epub(&[("a.xhtml", "<p>Byl pozdní večer</p>")]);
        let e = epub.clone();
        let k = stahni_z(mistni(move |_| http(&e))).await.unwrap().unwrap();
        assert!(k.data == epub);
        assert_eq!((k.soubor.as_str(), k.stranka.as_str()), ("Máj báseň.epub", "https://www.mlp.cz/katalog/titul/1"));
        assert!(stahni_z(mistni(|_| http(b"<html>Prihlaste se</html>"))).await.is_err());
        assert!(stahni_z(mistni(|_| b"HTTP/1.1 403 Forbidden\r\ncontent-length: 0\r\n\r\n".to_vec())).await.is_err());
    }

    #[tokio::test]
    async fn presmerovani_jinam_odmitne() {
        // Cíl skutečně existuje, takže bez kontroly by se stáhl.
        let epub = epub::tests::epub(&[]);
        let cil = mistni(move |_| http(&epub));
        assert!(stahni_z(cil.clone()).await.is_ok());
        let jinam = cil.replace("127.0.0.1", "localhost");
        let e = stahni_z(mistni(move |_| {
            format!("HTTP/1.1 302 Found\r\nlocation: {jinam}\r\ncontent-length: 0\r\n\r\n").into_bytes()
        }))
        .await
        .unwrap_err();
        assert!(format!("{e:?}").contains("nepovolenou adresu"), "{e:?}");
        assert!(stahni_z("http://localhost:1/x.epub".into()).await.is_err());
    }

    #[tokio::test]
    async fn prilis_velka_odpoved_se_utne() {
        let s = tempfile::tempdir().unwrap();
        let e = eknihy(&s, vec![], jen_mistni);
        let adresa = Url::parse(&mistni(|_| http(&[7; 5000]))).unwrap();
        assert_eq!(e.stahni(adresa.clone(), 5000).await.unwrap().len(), 5000);
        assert!(e.stahni(adresa, 4999).await.is_err());
    }
}
