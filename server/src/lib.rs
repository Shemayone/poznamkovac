pub mod db;
pub mod knihy;
pub mod soubory;
mod z3950;

use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::{SystemTime, UNIX_EPOCH};

use axum::extract::{DefaultBodyLimit, Query, Request, State};
use axum::http::{StatusCode, header};
use axum::middleware::{self, Next};
use axum::response::{IntoResponse, Response};
use axum::routing::{get, post};
use axum::{Json, Router};
use serde::Deserialize;
use sha2::{Digest, Sha256};
use tower_http::services::{ServeDir, ServeFile};

use db::{Db, Zaznam};
use knihy::Katalogy;
use soubory::Soubory;

pub struct Nastaveni {
    pub data: PathBuf,
    pub heslo: String,
    /// Složka se sestavenou webovou verzí appky.
    pub web: Option<PathBuf>,
}

pub(crate) struct Stav {
    db: Mutex<Db>,
    katalogy: Katalogy,
    soubory: Soubory,
    otisk_hesla: [u8; 32],
}

/// Chyba, kterou uvidí klient. Podrobnosti vnitřních chyb zůstávají jen v logu.
pub(crate) struct Chyba(StatusCode, String);

impl Chyba {
    pub(crate) fn nova(stav: StatusCode, text: impl Into<String>) -> Self {
        Self(stav, text.into())
    }
}

impl<E: Into<anyhow::Error>> From<E> for Chyba {
    fn from(e: E) -> Self {
        tracing::error!("{:#}", e.into());
        Self(StatusCode::INTERNAL_SERVER_ERROR, "vnitřní chyba serveru".into())
    }
}

impl IntoResponse for Chyba {
    fn into_response(self) -> Response {
        (self.0, Json(serde_json::json!({ "chyba": self.1 }))).into_response()
    }
}

pub fn aplikace(n: Nastaveni) -> anyhow::Result<Router> {
    anyhow::ensure!(n.heslo.chars().count() >= 16, "heslo musí mít aspoň 16 znaků");
    std::fs::create_dir_all(&n.data)?;
    let stav = Arc::new(Stav {
        db: Mutex::new(Db::otevri(&n.data.join("poznamkovac.sqlite"))?),
        katalogy: Katalogy::novy()?,
        soubory: Soubory::novy(n.data.join("soubory"))?,
        otisk_hesla: Sha256::digest(n.heslo.as_bytes()).into(),
    });

    let api = Router::new()
        .route("/stav", get(async || Json(serde_json::json!({ "verze": env!("CARGO_PKG_VERSION") }))))
        .route("/sync", post(synchronizace).layer(DefaultBodyLimit::max(32 * 1024 * 1024)))
        .route("/knihy", get(hledej_knihy))
        .route("/soubory/{otisk}", get(soubory::stahni).put(soubory::nahraj).layer(DefaultBodyLimit::disable()))
        .fallback(async || Chyba::nova(StatusCode::NOT_FOUND, "neznámá adresa"))
        .layer(middleware::from_fn_with_state(stav.clone(), prihlaseni))
        .with_state(stav);

    let app = Router::new().nest("/api", api);
    Ok(match n.web {
        Some(web) => app.fallback_service(ServeDir::new(&web).fallback(ServeFile::new(web.join("index.html")))),
        None => app,
    })
}

async fn prihlaseni(State(stav): State<Arc<Stav>>, pozadavek: Request, dal: Next) -> Response {
    let heslo = pozadavek
        .headers()
        .get(header::AUTHORIZATION)
        .and_then(|h| h.to_str().ok())
        .and_then(|h| h.strip_prefix("Bearer "));
    // Porovnávají se otisky, takže doba odpovědi neprozradí, kolik znaků hesla sedí.
    let sedi = heslo.is_some_and(|h| <[u8; 32]>::from(Sha256::digest(h.as_bytes())) == stav.otisk_hesla);
    if sedi {
        dal.run(pozadavek).await
    } else {
        Chyba::nova(StatusCode::UNAUTHORIZED, "chybí heslo nebo nesedí").into_response()
    }
}

#[derive(Deserialize)]
struct Synchronizace {
    od: i64,
    #[serde(default)]
    zmeny: Vec<Zaznam>,
}

async fn synchronizace(State(stav): State<Arc<Stav>>, Json(s): Json<Synchronizace>) -> Result<Json<db::Zmeny>, Chyba> {
    for z in &s.zmeny {
        db::over(z).map_err(|e| Chyba::nova(StatusCode::UNPROCESSABLE_ENTITY, e))?;
    }
    let ted = SystemTime::now().duration_since(UNIX_EPOCH)?.as_millis() as i64;
    let zmeny = tokio::task::spawn_blocking(move || {
        // Otrávený zámek nevadí: nedokončenou transakci SQLite vrátí zpět.
        let mut db = stav.db.lock().unwrap_or_else(|e| e.into_inner());
        db.synchronizuj(s.od.max(0), &s.zmeny, ted)
    })
    .await??;
    Ok(Json(zmeny))
}

#[derive(Deserialize)]
struct HledaniKnih {
    q: String,
}

async fn hledej_knihy(
    State(stav): State<Arc<Stav>>,
    Query(h): Query<HledaniKnih>,
) -> Result<Json<knihy::Vysledek>, Chyba> {
    let q = h.q.trim();
    if q.is_empty() || q.chars().count() > 200 {
        return Err(Chyba::nova(StatusCode::BAD_REQUEST, "zadej název nebo ISBN"));
    }
    Ok(Json(stav.katalogy.hledej(q).await))
}
