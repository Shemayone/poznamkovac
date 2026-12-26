//! Kontrola staženého EPUB a licence, kterou uvádí jeho tiráž.

use std::io::{Cursor, Read};

use anyhow::{Context, bail, ensure};
use zip::ZipArchive;

/// Kolik textu se nejvýš rozbalí při hledání licence.
const NEJVIC_TEXTU: usize = 32 * 1024 * 1024;
/// Zakódovaná písma nejsou ochrana proti čtení, takovou knihu otevře každá čtečka.
const KODOVANI_PISEM: &[&str] = &["http://www.idpf.org/2008/embedding", "http://ns.adobe.com/pdf/enc#RC"];

/// Ověří, že jde o celý EPUB bez ochrany proti kopírování, a vrátí poznámku o licenci.
pub fn over(data: &[u8]) -> anyhow::Result<String> {
    let mut zip = ZipArchive::new(Cursor::new(data)).context("soubor není EPUB")?;
    let mut zbyva = NEJVIC_TEXTU;
    let druh = cti(&mut zip, "mimetype", &mut zbyva)?;
    ensure!(druh.trim() == "application/epub+zip", "soubor není EPUB");
    ensure!(zip.index_for_name("META-INF/container.xml").is_some(), "EPUB nemá obsah");
    ensure!(zip.index_for_name("META-INF/rights.xml").is_none(), "EPUB má ochranu proti kopírování");
    if zip.index_for_name("META-INF/encryption.xml").is_some() {
        let xml = cti(&mut zip, "META-INF/encryption.xml", &mut zbyva)?;
        let dokument = roxmltree::Document::parse(&xml)?;
        let mut druhy = dokument.descendants().filter(|n| n.tag_name().name() == "EncryptionMethod");
        if druhy.any(|n| !n.attribute("Algorithm").is_some_and(|a| KODOVANI_PISEM.contains(&a))) {
            bail!("EPUB má ochranu proti kopírování");
        }
    }

    let stranky: Vec<String> = zip
        .file_names()
        .filter_map(Result::ok)
        .filter(|n| [".xhtml", ".html", ".htm"].iter().any(|p| n.to_ascii_lowercase().ends_with(p)))
        .map(|n| n.into_owned())
        .collect();
    let mut html = String::new();
    for s in stranky {
        if zbyva == 0 {
            break;
        }
        html += &cti(&mut zip, &s, &mut zbyva)?;
    }
    Ok(licence(&html))
}

fn cti(zip: &mut ZipArchive<Cursor<&[u8]>>, jmeno: &str, zbyva: &mut usize) -> anyhow::Result<String> {
    let mut data = Vec::new();
    zip.by_name(jmeno).with_context(|| format!("v EPUB chybí {jmeno}"))?.take(*zbyva as u64).read_to_end(&mut data)?;
    *zbyva -= data.len();
    Ok(String::from_utf8_lossy(&data).into_owned())
}

/// Knihovna do svých vydání píše, jestli je text volný („není vázán autorskými právy“),
/// a pod jakou licencí je vydání. Kde to chybí, nic si nedomýšlíme.
fn licence(html: &str) -> String {
    let text = bez_znacek(html);
    let prava = text.find("autorskými právy").map(|konec| {
        let slova: Vec<&str> = text[..konec].split_whitespace().rev().take(2).collect();
        slova == ["vázán", "není"]
    });
    let cc = creative_commons(html);
    match prava {
        Some(volne) => {
            let text = if volne {
                "Volné dílo, text už autorské právo nechrání."
            } else {
                "Text chrání autorské právo, kniha je jen pro vlastní potřebu."
            };
            cc.map_or_else(|| text.to_owned(), |cc| format!("{text} Vydání má licenci {cc}."))
        }
        None => cc.map_or_else(
            || "Licenci kniha neuvádí, ber ji jen pro vlastní potřebu.".to_owned(),
            |cc| format!("Licence {cc}."),
        ),
    }
}

/// První odkaz na licenci, třeba `creativecommons.org/licenses/by-nc-sa/3.0/cz/`.
fn creative_commons(html: &str) -> Option<String> {
    let (_, za) = html.split_once("creativecommons.org/licenses/")?;
    let mut casti = za.split(['/', '"', '\'', '<', ' ', ')']);
    let (druh, verze) = (casti.next()?, casti.next()?);
    let plati = druh.split('-').all(|d| ["by", "nc", "nd", "sa"].contains(&d))
        && matches!(verze, "1.0" | "2.0" | "2.5" | "3.0" | "4.0");
    plati.then(|| format!("CC {} {verze}", druh.to_uppercase()))
}

fn bez_znacek(html: &str) -> String {
    let mut text = String::with_capacity(html.len() / 2);
    let mut ve_znacce = false;
    for c in html.chars() {
        match c {
            '<' => ve_znacce = true,
            '>' if ve_znacce => {
                ve_znacce = false;
                text.push(' ');
            }
            _ if !ve_znacce => text.push(c),
            _ => {}
        }
    }
    text.replace("&nbsp;", " ").replace("&#160;", " ").split_whitespace().collect::<Vec<_>>().join(" ")
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;
    use std::io::Write;
    use zip::write::SimpleFileOptions;

    fn archiv(soubory: &[(&str, &str)]) -> Vec<u8> {
        let mut z = zip::ZipWriter::new(Cursor::new(Vec::new()));
        for (jmeno, obsah) in soubory {
            z.start_file(*jmeno, SimpleFileOptions::default().compression_method(zip::CompressionMethod::Stored))
                .unwrap();
            z.write_all(obsah.as_bytes()).unwrap();
        }
        z.finish().unwrap().into_inner()
    }

    pub(crate) fn epub(dalsi: &[(&str, &str)]) -> Vec<u8> {
        archiv(&[&[("mimetype", "application/epub+zip"), ("META-INF/container.xml", "<container/>")], dalsi].concat())
    }

    #[test]
    fn licence_z_tiraze() {
        let vydani =
            r#"<p>Vydání podléhá licenci <a href="http://creativecommons.org/licenses/by-nc-sa/3.0/cz/">CC</a></p>"#;
        let volna = format!("<p>Text díla (Máj), je\nnení&nbsp;vázán\n<a>autorskými právy</a>.</p>{vydani}");
        assert_eq!(
            over(&epub(&[("t.html", &volna)])).unwrap(),
            "Volné dílo, text už autorské právo nechrání. Vydání má licenci CC BY-NC-SA 3.0."
        );
        let chranena = "<p>Text díla (Čapek: Není nad X), je vázán autorskými právy a jeho použití…</p>";
        assert_eq!(licence(chranena), "Text chrání autorské právo, kniha je jen pro vlastní potřebu.");
        assert_eq!(licence("https://creativecommons.org/licenses/by/4.0/ Knihu lze"), "Licence CC BY 4.0.");
        assert!(licence("<p>© 2014</p>").starts_with("Licenci kniha neuvádí"));
        assert!(licence("creativecommons.org/licenses/podvrh/9/").starts_with("Licenci kniha neuvádí"));
    }

    #[test]
    fn co_neni_epub_neprojde() {
        let cely = epub(&[("t.html", "x")]);
        assert!(over(&cely[..cely.len() / 2]).is_err());
        assert!(over(b"<html>").is_err());
        assert!(over(&archiv(&[("a.txt", "x")])).is_err());
        assert!(over(&archiv(&[("mimetype", "application/zip"), ("META-INF/container.xml", "")])).is_err());
        assert!(over(&archiv(&[("mimetype", "application/epub+zip")])).is_err());
    }

    #[test]
    fn ochrana_proti_kopirovani_neprojde_ale_zakodovane_pismo_ano() {
        let sifra = |a: &str| format!(r#"<encryption><EncryptionMethod Algorithm="{a}"/></encryption>"#);
        let s = |a: &str| over(&epub(&[("META-INF/encryption.xml", &sifra(a))]));
        assert!(s("http://www.idpf.org/2008/embedding").is_ok());
        assert!(s("http://www.w3.org/2001/04/xmlenc#aes128-cbc").is_err());
        assert!(over(&epub(&[("META-INF/rights.xml", "<rights/>")])).is_err());
    }
}
