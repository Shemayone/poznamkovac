use axum::Router;
use axum::body::{Body, to_bytes};
use axum::http::{Request, StatusCode};
use poznamkovac_server::{Nastaveni, aplikace};
use serde_json::{Value, json};
use tower::ServiceExt;

const HESLO: &str = "zkusebni-heslo-1234";
const KRATKY_OTISK: &str = "6bf7c3a7e2b2b8f0a9ad3f4a2f9f9f0d";

fn server() -> (tempfile::TempDir, Router) {
    let slozka = tempfile::tempdir().unwrap();
    let app = aplikace(Nastaveni { data: slozka.path().into(), heslo: HESLO.into(), web: None }).unwrap();
    (slozka, app)
}

async fn posli(app: &Router, metoda: &str, cesta: &str, heslo: Option<&str>, telo: Body) -> (StatusCode, Vec<u8>) {
    let mut r = Request::builder().method(metoda).uri(cesta).header("content-type", "application/json");
    if let Some(h) = heslo {
        r = r.header("authorization", format!("Bearer {h}"));
    }
    let o = app.clone().oneshot(r.body(telo).unwrap()).await.unwrap();
    let stav = o.status();
    (stav, to_bytes(o.into_body(), usize::MAX).await.unwrap().to_vec())
}

fn otisk(data: &[u8]) -> String {
    use sha2::{Digest, Sha256};
    Sha256::digest(data).iter().map(|b| format!("{b:02x}")).collect()
}

#[tokio::test]
async fn bez_hesla_nic_nejde() {
    let (_s, app) = server();
    for cesta in ["/api/stav", "/api/knihy?q=x", "/api/eknihy?nazev=x", "/api/soubory/x", "/api/neco"] {
        assert_eq!(posli(&app, "GET", cesta, None, Body::empty()).await.0, StatusCode::UNAUTHORIZED, "{cesta}");
        assert_eq!(posli(&app, "GET", cesta, Some("spatne"), Body::empty()).await.0, StatusCode::UNAUTHORIZED);
    }
    assert_eq!(posli(&app, "GET", "/api/stav", Some(HESLO), Body::empty()).await.0, StatusCode::OK);
}

#[test]
fn kratke_heslo_server_nespusti() {
    let slozka = tempfile::tempdir().unwrap();
    assert!(aplikace(Nastaveni { data: slozka.path().into(), heslo: "kratke".into(), web: None }).is_err());
}

#[tokio::test]
async fn zmena_projde_na_druhe_zarizeni_i_po_restartu() {
    let (slozka, app) = server();
    let zmena = json!({ "od": 0, "zmeny": [
        { "druh": "blok", "id": "maj", "data": { "nazev": "Máj" }, "upraveno": 5 }
    ]});
    let (stav, _) = posli(&app, "POST", "/api/sync", Some(HESLO), Body::from(zmena.to_string())).await;
    assert_eq!(stav, StatusCode::OK);
    drop(app);

    let app = aplikace(Nastaveni { data: slozka.path().into(), heslo: HESLO.into(), web: None }).unwrap();
    let (_, telo) = posli(&app, "POST", "/api/sync", Some(HESLO), Body::from(r#"{"od":0}"#)).await;
    let v: Value = serde_json::from_slice(&telo).unwrap();
    assert_eq!(v["zmeny"][0]["data"]["nazev"], "Máj");
    assert_eq!(v["dalsi"], false);
}

#[tokio::test]
async fn neplatny_zaznam_neulozi_ani_zbytek_davky() {
    let (_s, app) = server();
    let z = json!({ "od": 0, "zmeny": [
        { "druh": "blok", "id": "dobry", "data": {}, "upraveno": 5 },
        { "druh": "blok", "id": "../spatny", "data": {}, "upraveno": 5 }
    ]});
    let (stav, _) = posli(&app, "POST", "/api/sync", Some(HESLO), Body::from(z.to_string())).await;
    assert_eq!(stav, StatusCode::UNPROCESSABLE_ENTITY);
    let (_, telo) = posli(&app, "POST", "/api/sync", Some(HESLO), Body::from(r#"{"od":0}"#)).await;
    assert_eq!(serde_json::from_slice::<Value>(&telo).unwrap()["zmeny"], json!([]));
}

#[tokio::test]
async fn soubor_se_nahraje_a_vrati_stejny() {
    let (slozka, app) = server();
    let data = "Pracovní list".repeat(10_000).into_bytes();
    let cesta = format!("/api/soubory/{}", otisk(&data));
    assert_eq!(posli(&app, "GET", &cesta, Some(HESLO), Body::empty()).await.0, StatusCode::NOT_FOUND);
    assert_eq!(posli(&app, "PUT", &cesta, Some(HESLO), Body::from(data.clone())).await.0, StatusCode::CREATED);
    assert_eq!(posli(&app, "PUT", &cesta, Some(HESLO), Body::from(data.clone())).await.0, StatusCode::OK);
    let (stav, zpet) = posli(&app, "GET", &cesta, Some(HESLO), Body::empty()).await;
    assert_eq!(stav, StatusCode::OK);
    assert!(zpet == data);
    assert_eq!(std::fs::read_dir(slozka.path().join("soubory")).unwrap().count(), 1);
}

#[tokio::test]
async fn poskozeny_soubor_se_neulozi() {
    let (slozka, app) = server();
    let cesta = format!("/api/soubory/{}", otisk(b"original"));
    assert_eq!(posli(&app, "PUT", &cesta, Some(HESLO), Body::from("jiny")).await.0, StatusCode::BAD_REQUEST);
    assert_eq!(std::fs::read_dir(slozka.path().join("soubory")).unwrap().count(), 0);
    for spatna in [KRATKY_OTISK, "..%2F..%2Fpoznamkovac.sqlite"] {
        let c = format!("/api/soubory/{spatna}");
        assert_eq!(posli(&app, "GET", &c, Some(HESLO), Body::empty()).await.0, StatusCode::BAD_REQUEST);
    }
}

#[tokio::test]
async fn prazdne_hledani_odmitne() {
    let (_s, app) = server();
    assert_eq!(posli(&app, "GET", "/api/knihy?q=%20", Some(HESLO), Body::empty()).await.0, StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn ekniha_mimo_seznam_se_nestahne() {
    let (_s, app) = server();
    for id in ["1", "https:%2F%2Fexample.com%2Fa.epub", "..%2F1"] {
        let cesta = format!("/api/eknihy/{id}");
        assert_eq!(posli(&app, "POST", &cesta, None, Body::empty()).await.0, StatusCode::UNAUTHORIZED);
        assert_eq!(posli(&app, "POST", &cesta, Some(HESLO), Body::empty()).await.0, StatusCode::NOT_FOUND, "{id}");
    }
    assert_eq!(
        posli(&app, "GET", "/api/eknihy?nazev=%20", Some(HESLO), Body::empty()).await.0,
        StatusCode::BAD_REQUEST
    );
}
