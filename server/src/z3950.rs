//! Dotazy do katalogu Národní knihovny ČR protokolem Z39.50.
//!
//! Protokol posílá zprávy v kódování BER: značka, délka, obsah. Potřebujeme jen tři
//! dvojice zpráv: zahájení, hledání a vydání záznamů ve formátu MARC 21.

use std::time::Duration;

use anyhow::{Context, bail, ensure};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpStream;

use crate::knihy::{Kniha, isbn};

const ADRESA: &str = "aleph.nkp.cz:9991";
/// Báze NKC se záznamy v UTF-8.
const BAZE: &str = "NKC-UTF";
const NEJVIC_ZAZNAMU: i64 = 50;
const NEJVIC_BAJTU: usize = 8 * 1024 * 1024;
const NEJVIC_ZANORENI: u8 = 16;

const SADA_BIB1: &[u8] = &[0x2a, 0x86, 0x48, 0xce, 0x13, 0x03, 0x01];
const MARC21: &[u8] = &[0x2a, 0x86, 0x48, 0xce, 0x13, 0x05, 0x0a];

/// Ve kterém rejstříku hledat (atribut 1 sady Bib-1).
#[derive(Clone, Copy)]
enum Rejstrik {
    Isbn = 7,
    Cokoli = 1016,
}

pub async fn hledej(dotaz: &str, kod: Option<&str>) -> anyhow::Result<Vec<Kniha>> {
    let podminky: Vec<(Rejstrik, &str)> = match kod {
        Some(k) => vec![(Rejstrik::Isbn, k)],
        None => slova(dotaz).map(|s| (Rejstrik::Cokoli, s)).collect(),
    };
    ensure!(!podminky.is_empty(), "prázdný dotaz");
    let zaznamy = tokio::time::timeout(Duration::from_secs(10), relace(&podminky)).await.context("vypršel čas")??;
    Ok(zaznamy.iter().filter_map(|z| kniha(z)).collect())
}

fn slova(dotaz: &str) -> impl Iterator<Item = &str> {
    dotaz.split(|c: char| !c.is_alphanumeric()).filter(|s| !s.is_empty()).take(8)
}

async fn relace(podminky: &[(Rejstrik, &str)]) -> anyhow::Result<Vec<Vec<u8>>> {
    let mut spojeni = TcpStream::connect(ADRESA).await?;
    let odpoved = vymen(&mut spojeni, &zahajeni(), 0xb5).await?;
    ensure!(najdi(&odpoved, &[0x8c])?.is_some_and(|b| b != [0]), "katalog odmítl spojení");

    let odpoved = vymen(&mut spojeni, &hledani(podminky), 0xb7).await?;
    ensure!(najdi(&odpoved, &[0x96])?.is_some_and(|b| b != [0]), "katalog dotaz odmítl");
    let pocet = cislo(najdi(&odpoved, &[0x97])?.context("chybí počet výsledků")?)?;
    if pocet == 0 {
        return Ok(Vec::new());
    }
    let odpoved = vymen(&mut spojeni, &vydani(pocet.min(NEJVIC_ZAZNAMU)), 0xb9).await?;
    let mut zaznamy = Vec::new();
    posbirej_marc(&odpoved, &mut zaznamy, 0)?;
    Ok(zaznamy)
}

/// Pošle zprávu a vrátí obsah odpovědi, která musí mít značku `ocekavana`.
async fn vymen(spojeni: &mut TcpStream, zprava: &[u8], ocekavana: u8) -> anyhow::Result<Vec<u8>> {
    spojeni.write_all(zprava).await?;
    let mut data = Vec::new();
    loop {
        if let Some((znacka, obsah, _)) = prvek(&data)? {
            ensure!(znacka == [ocekavana], "nečekaná odpověď {znacka:02x?}");
            return Ok(obsah.to_vec());
        }
        ensure!(data.len() < NEJVIC_BAJTU, "odpověď je příliš velká");
        if spojeni.read_buf(&mut data).await? == 0 {
            bail!("katalog zavřel spojení");
        }
    }
}

// ------------------------------------------------------------------ zprávy

fn zahajeni() -> Vec<u8> {
    ber(
        &[0xb4],
        &[
            ber(&[0x83], &[0x05, 0xe0]), // verze protokolu 1 až 3
            ber(&[0x84], &[0x06, 0xc0]), // umíme hledat a vydávat záznamy
            ber(&[0x85], &ber_cislo(1 << 20)),
            ber(&[0x86], &ber_cislo(1 << 20)),
            ber(&[0x9f, 0x6f], b"Poznamkovac"),
        ]
        .concat(),
    )
}

fn hledani(podminky: &[(Rejstrik, &str)]) -> Vec<u8> {
    let strom = podminky.iter().map(|(r, t)| podminka(*r, t)).reduce(a_zaroven).unwrap_or_default();
    let dotaz = ber(&[0xa1], &[ber(&[0x06], SADA_BIB1), strom].concat());
    ber(
        &[0xb6],
        &[
            // Záznamy si vyžádáme zvlášť, hledání má vrátit jen jejich počet.
            ber(&[0x8d], &ber_cislo(0)),
            ber(&[0x8e], &ber_cislo(1)),
            ber(&[0x8f], &ber_cislo(0)),
            ber(&[0x90], &[0xff]),
            ber(&[0x91], b"default"),
            ber(&[0xb2], &ber(&[0x9f, 0x69], BAZE.as_bytes())),
            ber(&[0xb5], &dotaz),
        ]
        .concat(),
    )
}

fn podminka(rejstrik: Rejstrik, text: &str) -> Vec<u8> {
    let atribut =
        ber(&[0x30], &[ber(&[0x9f, 0x78], &ber_cislo(1)), ber(&[0x9f, 0x79], &ber_cislo(rejstrik as i64))].concat());
    let vyraz = [ber(&[0xbf, 0x2c], &atribut), ber(&[0x9f, 0x2d], text.as_bytes())].concat();
    ber(&[0xa0], &ber(&[0xbf, 0x66], &vyraz))
}

fn a_zaroven(a: Vec<u8>, b: Vec<u8>) -> Vec<u8> {
    ber(&[0xa1], &[a, b, ber(&[0xbf, 0x2e], &ber(&[0x80], &[]))].concat())
}

fn vydani(pocet: i64) -> Vec<u8> {
    ber(
        &[0xb8],
        &[
            ber(&[0x9f, 0x1f], b"default"),
            ber(&[0x9e], &ber_cislo(1)),
            ber(&[0x9d], &ber_cislo(pocet)),
            ber(&[0xb3], &ber(&[0x80], b"F")),
            ber(&[0x9f, 0x68], MARC21),
        ]
        .concat(),
    )
}

// --------------------------------------------------------------------- BER

fn ber(znacka: &[u8], obsah: &[u8]) -> Vec<u8> {
    let mut v = znacka.to_vec();
    if obsah.len() < 0x80 {
        v.push(obsah.len() as u8);
    } else {
        let delka: Vec<u8> = obsah.len().to_be_bytes().into_iter().skip_while(|b| *b == 0).collect();
        v.push(0x80 | delka.len() as u8);
        v.extend(delka);
    }
    v.extend(obsah);
    v
}

fn ber_cislo(n: i64) -> Vec<u8> {
    let b = n.to_be_bytes();
    // Vynechají se úvodní bajty, které jen opakují znaménko.
    let zacatek = (0..7).find(|&i| !(b[i] == 0 && b[i + 1] < 0x80 || b[i] == 0xff && b[i + 1] >= 0x80)).unwrap_or(7);
    b[zacatek..].to_vec()
}

fn cislo(b: &[u8]) -> anyhow::Result<i64> {
    ensure!((1..=8).contains(&b.len()), "neplatné číslo");
    let zacatek = if b[0] >= 0x80 { -1 } else { 0 };
    Ok(b.iter().fold(zacatek, |n, x| n << 8 | i64::from(*x)))
}

/// Rozebere první prvek: značka, obsah a zbytek dat. Když ještě není celý, vrátí `None`.
#[allow(clippy::type_complexity)]
fn prvek(data: &[u8]) -> anyhow::Result<Option<(&[u8], &[u8], &[u8])>> {
    prvek_v(data, 0)
}

#[allow(clippy::type_complexity)]
fn prvek_v(data: &[u8], hloubka: u8) -> anyhow::Result<Option<(&[u8], &[u8], &[u8])>> {
    ensure!(hloubka < NEJVIC_ZANORENI, "příliš zanořená odpověď");
    let Some(&prvni) = data.first() else { return Ok(None) };
    let mut i = 1;
    if prvni & 0x1f == 0x1f {
        loop {
            let Some(b) = data.get(i) else { return Ok(None) };
            i += 1;
            ensure!(i <= 5, "příliš dlouhá značka");
            if b & 0x80 == 0 {
                break;
            }
        }
    }
    let znacka = &data[..i];
    let Some(&d) = data.get(i) else { return Ok(None) };
    i += 1;
    if d == 0x80 {
        // Délka není uvedená: obsah tvoří celé prvky a končí dvěma nulami.
        ensure!(prvni & 0x20 != 0, "nepodporovaná délka");
        let mut zbytek = &data[i..];
        loop {
            if let Some(dal) = zbytek.strip_prefix(&[0, 0]) {
                let konec = data.len() - zbytek.len();
                return Ok(Some((znacka, &data[i..konec], dal)));
            }
            let Some((_, _, dal)) = prvek_v(zbytek, hloubka + 1)? else { return Ok(None) };
            zbytek = dal;
        }
    }
    let delka = if d < 0x80 {
        usize::from(d)
    } else {
        let n = usize::from(d & 0x7f);
        ensure!((1..=4).contains(&n), "nepodporovaná délka");
        let Some(b) = data.get(i..i + n) else { return Ok(None) };
        i += n;
        b.iter().fold(0, |x, b| x << 8 | usize::from(*b))
    };
    ensure!(delka <= NEJVIC_BAJTU, "odpověď je příliš velká");
    let Some(obsah) = data.get(i..i + delka) else { return Ok(None) };
    Ok(Some((znacka, obsah, &data[i + delka..])))
}

fn prvky(mut data: &[u8], mut f: impl FnMut(&[u8], &[u8]) -> anyhow::Result<()>) -> anyhow::Result<()> {
    while !data.is_empty() {
        let (znacka, obsah, zbytek) = prvek(data)?.context("useknutá odpověď")?;
        f(znacka, obsah)?;
        data = zbytek;
    }
    Ok(())
}

fn najdi<'a>(mut data: &'a [u8], hledana: &[u8]) -> anyhow::Result<Option<&'a [u8]>> {
    while !data.is_empty() {
        let (znacka, obsah, zbytek) = prvek(data)?.context("useknutá odpověď")?;
        if znacka == hledana {
            return Ok(Some(obsah));
        }
        data = zbytek;
    }
    Ok(None)
}

/// Najde záznamy zabalené v typu EXTERNAL (0x28), ať jsou zanořené jakkoli.
fn posbirej_marc(data: &[u8], do_: &mut Vec<Vec<u8>>, hloubka: u8) -> anyhow::Result<()> {
    ensure!(hloubka < NEJVIC_ZANORENI, "příliš zanořená odpověď");
    prvky(data, |znacka, obsah| {
        if znacka == [0x28] {
            if najdi(obsah, &[0x06])? == Some(MARC21)
                && let Some(marc) = najdi(obsah, &[0x81])?
            {
                do_.push(marc.to_vec());
            }
        } else if znacka[0] & 0x20 != 0 {
            posbirej_marc(obsah, do_, hloubka + 1)?;
        }
        Ok(())
    })
}

// -------------------------------------------------------------------- MARC

/// Podpole jednoho pole záznamu, třeba `("245", [('a', "Máj /"), …])`.
type Pole = (String, Vec<(char, String)>);

fn marc(z: &[u8]) -> Option<Vec<Pole>> {
    let cislo = |b: &[u8]| std::str::from_utf8(b).ok()?.parse::<usize>().ok();
    let data = cislo(z.get(12..17)?)?;
    let adresar = z.get(24..data.checked_sub(1)?)?;
    let mut pole = Vec::new();
    for p in adresar.as_chunks::<12>().0 {
        let (delka, start) = (cislo(&p[3..7])?, cislo(&p[7..12])?);
        let obsah = z.get(data + start..data + start + delka)?;
        let podpole = obsah
            .split(|b| *b == 0x1f)
            .skip(1)
            .filter_map(|s| {
                let text = String::from_utf8_lossy(s.strip_suffix(&[0x1e]).unwrap_or(s)).into_owned();
                let kod = text.chars().next()?;
                Some((kod, text[kod.len_utf8()..].trim().to_owned()))
            })
            .collect();
        pole.push((String::from_utf8_lossy(&p[..3]).into_owned(), podpole));
    }
    Some(pole)
}

/// Údaje o knize ze záznamu. `None` pro noviny, hudbu a další věci, které nejsou kniha.
fn kniha(zaznam: &[u8]) -> Option<Kniha> {
    if zaznam.get(6..8)? != b"am" {
        return None;
    }
    let pole = marc(zaznam)?;
    let prvni = |cisla: &[&str], kod: char| {
        pole.iter()
            .filter(|(c, _)| cisla.contains(&c.as_str()))
            .flat_map(|(_, p)| p)
            .find(|(k, t)| *k == kod && !t.is_empty())
            .map(|(_, t)| ocisti(t))
    };
    let nazev = [prvni(&["245"], 'a'), prvni(&["245"], 'b')].into_iter().flatten().collect::<Vec<_>>().join(": ");
    let mut autori: Vec<String> = Vec::new();
    for (cislo, podpole) in &pole {
        let role: Vec<_> = podpole.iter().filter(|(k, _)| *k == '4').map(|(_, t)| t.as_str()).collect();
        let autor = match cislo.as_str() {
            "100" => role.is_empty() || role.contains(&"aut"),
            "700" => role.contains(&"aut"),
            _ => false,
        };
        if let Some((_, jmeno)) = podpole.iter().find(|(k, _)| autor && *k == 'a') {
            let jmeno = jmeno_dopredu(jmeno);
            if !autori.contains(&jmeno) {
                autori.push(jmeno);
            }
        }
    }
    let rok = prvni(&["260", "264"], 'c')
        .and_then(|t| t.split(|c: char| !c.is_ascii_digit()).find(|s| s.len() == 4).map(str::to_owned));
    let kod = pole
        .iter()
        .filter(|(c, _)| c == "020")
        .flat_map(|(_, p)| p)
        .filter(|(k, _)| *k == 'a')
        .find_map(|(_, t)| isbn(t.split(' ').next()?));
    (!nazev.is_empty()).then(|| Kniha {
        nazev,
        autori,
        nakladatel: prvni(&["260", "264"], 'b'),
        rok,
        isbn: kod,
        zdroj: "Národní knihovna",
    })
}

/// Odstraní oddělovače, kterými katalog končí každé podpole („Máj /“).
pub(crate) fn ocisti(t: &str) -> String {
    t.trim_end_matches([' ', '/', ':', ';', ',', '=']).trim().to_owned()
}

pub(crate) fn jmeno_dopredu(t: &str) -> String {
    let t = ocisti(t);
    match t.split_once(", ") {
        Some((prijmeni, jmeno)) => format!("{jmeno} {prijmeni}"),
        None => t,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn zaznam(druh: &str, pole: &[(&str, &str)]) -> Vec<u8> {
        let (mut adresar, mut data) = (String::new(), Vec::new());
        for (cislo, obsah) in pole {
            let o = format!("{}\u{1e}", obsah.replace('$', "\u{1f}"));
            adresar += &format!("{cislo}{:04}{:05}", o.len(), data.len());
            data.extend(o.into_bytes());
        }
        let zaklad = 24 + adresar.len() + 1;
        let celkem = zaklad + data.len() + 1;
        let mut z = format!("{celkem:05}n{druh} a22{zaklad:05} a 4500{adresar}\u{1e}").into_bytes();
        z.extend(data);
        z.push(0x1d);
        z
    }

    fn kosek() -> Vec<u8> {
        zaznam(
            "am",
            &[
                ("001", "nkc20091993995"),
                ("020", "  $a978-80-247-1116-4$q(brož.)"),
                ("100", "1 $aKosek, Jiří,$d1975-$4aut"),
                ("245", "10$aPHP a XML /$cJiří Kosek"),
                ("260", "  $aPraha :$bGrada,$c2009"),
                ("700", "1 $aNovák, Petr$4red"),
            ],
        )
    }

    #[test]
    fn zaznam_z_katalogu() {
        assert_eq!(
            kniha(&kosek()),
            Some(Kniha {
                nazev: "PHP a XML".into(),
                autori: vec!["Jiří Kosek".into()],
                nakladatel: Some("Grada".into()),
                rok: Some("2009".into()),
                isbn: Some("9788024711164".into()),
                zdroj: "Národní knihovna",
            })
        );
        assert_eq!(kniha(&zaznam("jm", &[("245", "10$aKytice (deska)")])), None);
    }

    #[test]
    fn stary_zaznam_bez_isbn_a_s_rokem_v_zavorce() {
        let k =
            kniha(&zaznam("am", &[("245", "10$aMáj :$bbáseň /$cK.H. Mácha"), ("264", " 1$bOtto,$c[1905?]")])).unwrap();
        assert_eq!((k.nazev.as_str(), k.rok.as_deref(), k.isbn), ("Máj: báseň", Some("1905"), None));
    }

    #[test]
    fn zaznamy_se_najdou_v_zabalene_odpovedi() {
        let externi = ber(&[0x28], &[ber(&[0x06], MARC21), ber(&[0x81], &kosek())].concat());
        let polozka = ber(&[0x30], &[ber(&[0x80], b"NKC"), ber(&[0xa1], &ber(&[0xa1], &externi))].concat());
        let odpoved = [ber(&[0x98], &[1]), ber(&[0xbc], &[polozka.clone(), polozka].concat())].concat();
        let mut nalezene = Vec::new();
        posbirej_marc(&odpoved, &mut nalezene, 0).unwrap();
        assert_eq!(nalezene, vec![kosek(), kosek()]);
    }

    #[test]
    fn odpoved_bez_uvedene_delky() {
        let bez_delky = |z: &[u8], obsah: &[u8]| [z, &[0x80], obsah, &[0, 0]].concat();
        let externi = bez_delky(&[0x28], &[ber(&[0x06], MARC21), ber(&[0x81], &kosek())].concat());
        let zprava = bez_delky(&[0xb9], &bez_delky(&[0xbc], &bez_delky(&[0x30], &externi)));
        for i in 0..zprava.len() {
            assert_eq!(prvek(&zprava[..i]).unwrap(), None, "{i}");
        }
        let (znacka, obsah, zbytek) = prvek(&zprava).unwrap().unwrap();
        assert_eq!((znacka, zbytek), (&[0xb9][..], &[][..]));
        let mut nalezene = Vec::new();
        posbirej_marc(obsah, &mut nalezene, 0).unwrap();
        assert_eq!(nalezene, vec![kosek()]);
        assert!(prvek(&[0x30, 0x80].repeat(1000)).is_err());
    }

    #[test]
    fn poskozena_data_neshodi_server() {
        let cely = kosek();
        for i in 0..cely.len() {
            let _ = kniha(&cely[..i]);
            let mut zmeneny = cely.clone();
            zmeneny[i] = zmeneny[i].wrapping_add(91);
            let _ = kniha(&zmeneny);
            let _ = posbirej_marc(&zmeneny, &mut Vec::new(), 0);
        }
        assert!(prvek(&[0x30, 0x85, 1, 1, 1, 1, 1]).is_err());
        assert!(prvek(&[0x30, 0x84, 0xff, 0xff, 0xff, 0xff]).is_err());
        assert_eq!(prvek(&[0x30, 0x05, 1]).unwrap(), None);
    }

    #[test]
    fn cisla_a_delky() {
        for n in [0, 1, 127, 128, 255, 256, 1016, 1 << 20, -1, -129] {
            assert_eq!(cislo(&ber_cislo(n)).unwrap(), n);
        }
        assert_eq!(ber_cislo(128), [0, 128]);
        for n in [0, 127, 128, 255, 256, 70_000] {
            let b = ber(&[0x30], &vec![7; n]);
            assert_eq!(prvek(&b).unwrap().unwrap().1.len(), n);
        }
    }

    #[test]
    fn slova_dotazu() {
        assert_eq!(slova("  Němcová, Božena: Babička!").collect::<Vec<_>>(), ["Němcová", "Božena", "Babička"]);
        assert_eq!(slova("?!").count(), 0);
    }
}
