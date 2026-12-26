//! Soubory jsou uložené pod svým otiskem SHA-256. Stejný soubor je na disku jen jednou
//! a při nahrávání se pozná, že dorazil celý.

use std::path::PathBuf;
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};

use axum::body::Body;
use axum::extract::{Path, Request, State};
use axum::http::{StatusCode, header};
use axum::response::{IntoResponse, Response};
use futures_util::StreamExt;
use sha2::{Digest, Sha256};
use tokio::io::AsyncWriteExt;
use tower_http::services::ServeFile;

use crate::{Chyba, Stav};

const MAX_SOUBOR: u64 = 200 * 1024 * 1024;

pub struct Soubory {
    slozka: PathBuf,
    poradi: AtomicU64,
}

impl Soubory {
    pub fn novy(slozka: PathBuf) -> anyhow::Result<Self> {
        std::fs::create_dir_all(&slozka)?;
        // Zbytky po nahrávání přerušeném pádem nebo restartem.
        for p in std::fs::read_dir(&slozka)? {
            let cesta = p?.path();
            if cesta.extension().is_some_and(|e| e == "cast") {
                std::fs::remove_file(cesta)?;
            }
        }
        Ok(Self { slozka, poradi: AtomicU64::new(0) })
    }

    fn cesta(&self, otisk: &str) -> Result<PathBuf, Chyba> {
        let plati = otisk.len() == 64 && otisk.bytes().all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f'));
        if plati {
            Ok(self.slozka.join(otisk))
        } else {
            Err(Chyba::nova(StatusCode::BAD_REQUEST, "neplatný otisk souboru"))
        }
    }

    /// Uloží data pod jejich otisk. Vrátí false, když tam už byla.
    async fn prijmi(&self, telo: Body, otisk: &str) -> Result<bool, Chyba> {
        let cil = self.cesta(otisk)?;
        if tokio::fs::try_exists(&cil).await? {
            return Ok(false);
        }
        let cast = self.slozka.join(format!("{}.cast", self.poradi.fetch_add(1, Ordering::Relaxed)));
        match zapis(telo, &cast, otisk).await {
            Ok(()) => {
                tokio::fs::rename(&cast, &cil).await?;
                Ok(true)
            }
            Err(e) => {
                let _ = tokio::fs::remove_file(&cast).await;
                Err(e)
            }
        }
    }

    /// Uloží soubor, který server sám stáhl, a vrátí jeho otisk.
    pub(crate) async fn uloz(&self, data: Vec<u8>) -> Result<String, Chyba> {
        let otisk = hex(&Sha256::digest(&data));
        self.prijmi(Body::from(data), &otisk).await?;
        Ok(otisk)
    }
}

fn hex(bajty: &[u8]) -> String {
    bajty.iter().map(|b| format!("{b:02x}")).collect()
}

pub(crate) async fn stahni(
    State(stav): State<Arc<Stav>>,
    Path(otisk): Path<String>,
    pozadavek: Request,
) -> Result<Response, Chyba> {
    let cesta = stav.soubory.cesta(&otisk)?;
    if !tokio::fs::try_exists(&cesta).await? {
        return Err(Chyba::nova(StatusCode::NOT_FOUND, "soubor na serveru není"));
    }
    let mut odpoved = ServeFile::new(cesta).try_call(pozadavek).await?.map(Body::new);
    let h = odpoved.headers_mut();
    // Prohlížeč nesmí nahraný soubor spustit jako stránku z naší adresy.
    h.insert(header::CONTENT_TYPE, "application/octet-stream".parse()?);
    h.insert(header::X_CONTENT_TYPE_OPTIONS, "nosniff".parse()?);
    h.insert(header::CONTENT_DISPOSITION, "attachment".parse()?);
    Ok(odpoved.into_response())
}

pub(crate) async fn nahraj(
    State(stav): State<Arc<Stav>>,
    Path(otisk): Path<String>,
    telo: Body,
) -> Result<StatusCode, Chyba> {
    let nove = stav.soubory.prijmi(telo, &otisk).await?;
    Ok(if nove { StatusCode::CREATED } else { StatusCode::OK })
}

async fn zapis(telo: Body, cast: &std::path::Path, otisk: &str) -> Result<(), Chyba> {
    let mut soubor = tokio::fs::File::create(cast).await?;
    let mut hash = Sha256::new();
    let mut velikost = 0u64;
    let mut proud = telo.into_data_stream();
    while let Some(kus) = proud.next().await {
        let kus = kus.map_err(|_| Chyba::nova(StatusCode::BAD_REQUEST, "nahrávání se přerušilo"))?;
        velikost += kus.len() as u64;
        if velikost > MAX_SOUBOR {
            return Err(Chyba::nova(StatusCode::PAYLOAD_TOO_LARGE, "soubor je větší než 200 MB"));
        }
        hash.update(&kus);
        soubor.write_all(&kus).await?;
    }
    if hex(&hash.finalize()) != otisk {
        return Err(Chyba::nova(StatusCode::BAD_REQUEST, "soubor nedorazil celý"));
    }
    soubor.sync_all().await?;
    Ok(())
}
