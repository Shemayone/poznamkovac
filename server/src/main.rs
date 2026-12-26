use std::env;
use std::path::PathBuf;

use anyhow::Context;
use poznamkovac_server::{Nastaveni, aplikace};

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    tracing_subscriber::fmt().init();
    let adresa = env::var("POZNAMKOVAC_ADRESA").unwrap_or_else(|_| "127.0.0.1:8080".into());
    let app = aplikace(Nastaveni {
        data: env::var("POZNAMKOVAC_DATA").unwrap_or_else(|_| "data".into()).into(),
        heslo: env::var("POZNAMKOVAC_HESLO").context("nastav POZNAMKOVAC_HESLO (aspoň 16 znaků)")?,
        web: env::var("POZNAMKOVAC_WEB").ok().map(PathBuf::from),
    })?;
    let naslouchani = tokio::net::TcpListener::bind(&adresa).await.with_context(|| format!("adresa {adresa}"))?;
    tracing::info!("server běží na http://{}", naslouchani.local_addr()?);
    axum::serve(naslouchani, app).with_graceful_shutdown(konec()).await?;
    Ok(())
}

async fn konec() {
    let ctrl_c = async {
        let _ = tokio::signal::ctrl_c().await;
    };
    #[cfg(unix)]
    {
        use tokio::signal::unix::{SignalKind, signal};
        match signal(SignalKind::terminate()) {
            Ok(mut term) => tokio::select! { _ = ctrl_c => {}, _ = term.recv() => {} },
            Err(_) => ctrl_c.await,
        }
    }
    #[cfg(not(unix))]
    ctrl_c.await;
}
