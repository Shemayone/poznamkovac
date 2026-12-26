//! Hledání knih ve veřejných katalozích podle ISBN nebo názvu.

use std::time::Duration;

use serde::Serialize;
use serde_json::Value;

#[derive(Debug, Clone, Default, PartialEq, Serialize)]
pub struct Kniha {
    pub nazev: String,
    pub autori: Vec<String>,
    pub nakladatel: Option<String>,
    pub rok: Option<String>,
    pub isbn: Option<String>,
    pub zdroj: &'static str,
}

#[derive(Debug, Serialize)]
pub struct Vysledek {
    pub knihy: Vec<Kniha>,
    /// Katalogy, které se nepodařilo prohledat.
    pub nedostupne: Vec<&'static str>,
}

/// Vrátí ISBN bez pomlček, pokud sedí kontrolní číslice.
pub fn isbn(text: &str) -> Option<String> {
    let c: String =
        text.chars().filter(|c| !matches!(c, '-' | ' ' | '\u{2010}'..='\u{2013}')).collect::<String>().to_uppercase();
    let cislice = |zn: char| zn.to_digit(10);
    let plati = match c.len() {
        13 => {
            let d: Vec<u32> = c.chars().map(cislice).collect::<Option<_>>()?;
            d.iter().enumerate().map(|(i, x)| x * if i % 2 == 0 { 1 } else { 3 }).sum::<u32>() % 10 == 0
        }
        10 => {
            let mut soucet = 0;
            for (i, zn) in c.chars().enumerate() {
                let x = if zn == 'X' && i == 9 { 10 } else { cislice(zn)? };
                soucet += x * (10 - i as u32);
            }
            soucet % 11 == 0
        }
        _ => false,
    };
    plati.then_some(c)
}

pub struct Katalogy {
    klient: reqwest::Client,
}

impl Katalogy {
    pub fn novy() -> anyhow::Result<Self> {
        let klient = reqwest::Client::builder()
            .user_agent("Poznamkovac/0.1 (+https://github.com/Shemayone/poznamkovac)")
            .timeout(Duration::from_secs(10))
            .build()?;
        Ok(Self { klient })
    }

    pub async fn hledej(&self, dotaz: &str) -> Vysledek {
        let kod = isbn(dotaz);
        let (google, open) = tokio::join!(self.google(dotaz, kod.as_deref()), self.open_library(dotaz, kod.as_deref()));
        let mut nedostupne = Vec::new();
        let mut knihy = Vec::new();
        for (jmeno, vysledek) in [("Google Books", google), ("Open Library", open)] {
            match vysledek {
                Ok(k) => knihy.extend(k),
                Err(e) => {
                    tracing::warn!("{jmeno}: {e:#}");
                    nedostupne.push(jmeno);
                }
            }
        }
        Vysledek { knihy: bez_dvojniku(knihy), nedostupne }
    }

    async fn json(&self, url: &str, parametry: &[(&str, &str)]) -> anyhow::Result<Value> {
        Ok(self.klient.get(url).query(parametry).send().await?.error_for_status()?.json().await?)
    }

    async fn google(&self, dotaz: &str, kod: Option<&str>) -> anyhow::Result<Vec<Kniha>> {
        let q = kod.map_or_else(|| dotaz.to_owned(), |k| format!("isbn:{k}"));
        let v = self
            .json(
                "https://www.googleapis.com/books/v1/volumes",
                &[("q", q.as_str()), ("maxResults", "20"), ("printType", "books"), ("country", "CZ")],
            )
            .await?;
        Ok(cti_google(&v))
    }

    async fn open_library(&self, dotaz: &str, kod: Option<&str>) -> anyhow::Result<Vec<Kniha>> {
        let q = kod.map_or_else(|| dotaz.to_owned(), |k| format!("isbn:{k}"));
        let v = self
            .json(
                "https://openlibrary.org/search.json",
                &[("q", q.as_str()), ("limit", "20"), ("fields", "title,author_name,first_publish_year,publisher")],
            )
            .await?;
        Ok(cti_open_library(&v, kod))
    }
}

fn text(v: &Value) -> Option<String> {
    v.as_str().map(str::trim).filter(|s| !s.is_empty()).map(str::to_owned)
}

fn texty(v: &Value) -> Vec<String> {
    v.as_array().into_iter().flatten().filter_map(text).collect()
}

fn cti_google(v: &Value) -> Vec<Kniha> {
    let polozky = v["items"].as_array().into_iter().flatten();
    polozky
        .filter_map(|p| {
            let i = &p["volumeInfo"];
            let nazev = text(&i["title"])?;
            let kody = i["industryIdentifiers"].as_array().into_iter().flatten();
            let mut kody: Vec<_> = kody.filter_map(|k| isbn(k["identifier"].as_str()?)).collect();
            kody.sort_by_key(|k| std::cmp::Reverse(k.len()));
            Some(Kniha {
                nazev: match text(&i["subtitle"]) {
                    Some(pod) => format!("{nazev}: {pod}"),
                    None => nazev,
                },
                autori: texty(&i["authors"]),
                nakladatel: text(&i["publisher"]),
                rok: text(&i["publishedDate"]).map(|d| d.chars().take(4).collect()),
                isbn: kody.into_iter().next(),
                zdroj: "Google Books",
            })
        })
        .collect()
}

/// Open Library vrací dílo, ne konkrétní vydání. Rok a nakladatele proto bereme jen tehdy,
/// když je jasné, ke kterému vydání patří.
fn cti_open_library(v: &Value, kod: Option<&str>) -> Vec<Kniha> {
    let polozky = v["docs"].as_array().into_iter().flatten();
    polozky
        .filter_map(|d| {
            let nakladatele = texty(&d["publisher"]);
            let jedine = nakladatele.len() == 1;
            Some(Kniha {
                nazev: text(&d["title"])?,
                autori: texty(&d["author_name"]),
                nakladatel: jedine.then(|| nakladatele[0].clone()),
                rok: d["first_publish_year"].as_i64().filter(|_| jedine).map(|r| r.to_string()),
                isbn: kod.map(str::to_owned),
                zdroj: "Open Library",
            })
        })
        .collect()
}

fn bez_dvojniku(knihy: Vec<Kniha>) -> Vec<Kniha> {
    let mut videne = std::collections::HashSet::new();
    knihy
        .into_iter()
        .filter(|k| {
            let klic = k.isbn.clone().unwrap_or_else(|| {
                format!("{}|{}|{:?}", k.nazev.to_lowercase(), k.autori.join(",").to_lowercase(), k.rok)
            });
            videne.insert(klic)
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn isbn_kontroluje_cislici() {
        assert_eq!(isbn("978-80-247-1116-4").as_deref(), Some("9788024711164"));
        assert_eq!(isbn("0-8044-2957-x").as_deref(), Some("080442957X"));
        assert_eq!(isbn("978-80-247-1116-5"), None);
        assert_eq!(isbn("Kytice"), None);
        assert_eq!(isbn("žluťoučký1"), None);
    }

    #[test]
    fn google_i_neuplny_zaznam() {
        let v = json!({ "items": [
            { "volumeInfo": { "title": "Kytice", "authors": ["Karel Jaromír Erben"], "publishedDate": "2009-05-01",
                "industryIdentifiers": [{ "type": "OTHER", "identifier": "UOM:1" },
                    { "type": "ISBN_13", "identifier": "9788024711164" }] } },
            { "volumeInfo": { "title": "Bez autora" } },
            { "volumeInfo": {} }
        ]});
        let k = cti_google(&v);
        assert_eq!(k.len(), 2);
        assert_eq!(k[0].rok.as_deref(), Some("2009"));
        assert_eq!(k[0].isbn.as_deref(), Some("9788024711164"));
        assert!(k[1].autori.is_empty());
        assert!(cti_google(&json!({ "totalItems": 0 })).is_empty());
    }

    #[test]
    fn open_library_nehada_vydani() {
        let v = json!({ "docs": [
            { "title": "Babička", "author_name": ["Božena Němcová"], "first_publish_year": 1855, "publisher": ["A", "B"] },
            { "title": "Máj", "first_publish_year": 1997, "publisher": ["A"] }
        ]});
        let k = cti_open_library(&v, None);
        assert_eq!((k[0].nakladatel.clone(), k[0].rok.clone()), (None, None));
        assert_eq!(k[1].rok.as_deref(), Some("1997"));
    }

    #[test]
    fn stejna_kniha_ze_dvou_katalogu_je_jednou() {
        let k = |zdroj| Kniha { nazev: "Máj".into(), isbn: Some("9788024711164".into()), zdroj, ..Default::default() };
        let v = bez_dvojniku(vec![k("Google Books"), k("Open Library")]);
        assert_eq!(v.len(), 1);
        assert_eq!(v[0].zdroj, "Google Books");
    }
}
