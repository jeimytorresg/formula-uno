//! Capa de presentación: HTTP ⇄ dominio. Sin reglas de negocio; solo
//! extrae datos, llama al servicio y elige el código de estado.

mod dto;
mod error;
mod handlers;

use std::sync::Arc;

use axum::Router;
use axum::routing::{get, post};

use crate::business::repository::RaceRepository;
use crate::business::service::RaceService;

pub use error::ApiError;

pub fn router<R: RaceRepository + 'static>(service: Arc<RaceService<R>>) -> Router {
    Router::new()
        .route("/health", get(handlers::health))
        .route("/laps", post(handlers::post_lap::<R>))
        .route("/sync/batch", post(handlers::sync_batch::<R>))
        .route("/leaderboard", get(handlers::leaderboard::<R>))
        .fallback(handlers::not_found)
        .with_state(service)
}

#[cfg(test)]
mod tests;
