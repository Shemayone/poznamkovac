//! Zkouška proti skutečným katalogům. Běžně se přeskakuje, protože potřebuje internet:
//! `cargo test --test katalogy -- --ignored --nocapture`

use poznamkovac_server::eknihy::Eknihy;
use poznamkovac_server::knihy::Katalogy;

#[tokio::test]
#[ignore = "potřebuje internet"]
async fn katalogy_znaji_ceske_knihy() {
    tracing_subscriber::fmt().init();
    let katalogy = Katalogy::novy().unwrap();
    for dotaz in ["Kytice Erben", "Babička Němcová", "Máj Mácha", "9788024711164"] {
        let v = katalogy.hledej(dotaz).await;
        println!("{dotaz}: {} knih, nedostupné: {:?}", v.knihy.len(), v.nedostupne);
        for k in v.knihy.iter().take(4) {
            println!("  {k:?}");
        }
        assert!(v.nedostupne.is_empty(), "{dotaz}");
        assert!(v.knihy.iter().any(|k| k.zdroj == "Národní knihovna"), "{dotaz}");
    }
}

/// Stáhne jen první stránku seznamu a jednu knihu, ať zkouška knihovnu nezatěžuje.
#[tokio::test]
#[ignore = "potřebuje internet"]
async fn knihovna_vyda_volnou_eknihu() {
    let slozka = tempfile::tempdir().unwrap();
    let eknihy = Eknihy::nove(slozka.path().join("eknihy.json")).unwrap();
    eknihy.stahni_seznam(1).await.unwrap();
    let nalezene = eknihy.hledej("První parta", "Karel Čapek").eknihy;
    println!("{nalezene:?}");
    let kniha = nalezene.first().expect("první stránka seznamu obsahuje První partu");
    assert!(kniha.presna && kniha.ke_stazeni);
    let k = eknihy.stahni_knihu(&kniha.id).await.unwrap().unwrap();
    println!("{} ({} B), {}, {}", k.soubor, k.data.len(), k.stranka, k.licence);
    assert!(k.data.starts_with(b"PK"));
}
