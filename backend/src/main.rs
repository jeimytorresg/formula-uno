//! Único lugar que conoce a las tres capas: las conecta y arranca el servidor.

use std::env;
use std::sync::Arc;

use f1_backend::business::service::RaceService;
use f1_backend::persistence::{PgRaceRepository, connect_and_migrate};
use f1_backend::presentation::router;
use tracing_subscriber::EnvFilter;

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    tracing_subscriber::fmt()
        .with_env_filter(EnvFilter::try_from_default_env().unwrap_or_else(|_| "info".into()))
        .init();

    let database_url = env::var("DATABASE_URL")?;
    let bind_addr = env::var("BIND_ADDR").unwrap_or_else(|_| "0.0.0.0:8080".to_string());

    let pool = connect_and_migrate(&database_url).await?;
    let service = Arc::new(RaceService::new(PgRaceRepository::new(pool)));

    let listener = tokio::net::TcpListener::bind(&bind_addr).await?;
    tracing::info!("listening on {bind_addr}");
    axum::serve(listener, router(service))
        .with_graceful_shutdown(async {
            let _ = tokio::signal::ctrl_c().await;
        })
        .await?;
    Ok(())
}
