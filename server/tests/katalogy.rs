//! Zkouška proti skutečným katalogům. Běžně se přeskakuje, protože potřebuje internet:
//! `cargo test --test katalogy -- --ignored --nocapture`

use poznamkovac_server::knihy::Katalogy;

#[tokio::test]
#[ignore = "potřebuje internet"]
async fn katalogy_znaji_ceske_knihy() {
    let katalogy = Katalogy::novy().unwrap();
    for dotaz in ["Kytice Erben", "Babička Němcová", "9788024711164"] {
        let v = katalogy.hledej(dotaz).await;
        println!("{dotaz}: {} knih, nedostupné: {:?}", v.knihy.len(), v.nedostupne);
        for k in v.knihy.iter().take(4) {
            println!("  {k:?}");
        }
        assert!(!v.knihy.is_empty(), "{dotaz}");
    }
}
