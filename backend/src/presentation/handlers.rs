use std::sync::Arc;

use axum::Json;
use axum::extract::{FromRequest, FromRequestParts, State};
use axum::http::StatusCode;
use chrono::{DateTime, Utc};
use serde_json::{Value, json};

use super::dto::{
    BatchRequest, BatchResponse, LapRequest, LapResponse, LeaderboardQuery, LeaderboardResponse,
    parse_batch_item,
};
use super::error::ApiError;
use crate::business::model::SubmitOutcome;
use crate::business::repository::RaceRepository;
use crate::business::service::RaceService;

type Service<R> = State<Arc<RaceService<R>>>;

/// `Json` con los errores de parseo en el formato de error de la API.
#[derive(FromRequest)]
#[from_request(via(axum::Json), rejection(ApiError))]
pub struct ApiJson<T>(T);

#[derive(FromRequestParts)]
#[from_request(via(axum::extract::Query), rejection(ApiError))]
pub struct ApiQuery<T>(T);

pub async fn health() -> Json<Value> {
    Json(json!({ "status": "ok" }))
}

pub async fn not_found() -> ApiError {
    ApiError::new(StatusCode::NOT_FOUND, "not_found", "route not found")
}

pub async fn post_lap<R: RaceRepository + 'static>(
    State(service): Service<R>,
    ApiJson(body): ApiJson<LapRequest>,
) -> Result<(StatusCode, Json<LapResponse>), ApiError> {
    let id = body.id;
    let outcome = service.submit_lap(body.into()).await?;
    let status = match outcome {
        SubmitOutcome::Created => StatusCode::CREATED,
        SubmitOutcome::Duplicate => StatusCode::OK,
    };
    Ok((status, Json(LapResponse::new(id, outcome))))
}

pub async fn sync_batch<R: RaceRepository + 'static>(
    State(service): Service<R>,
    ApiJson(body): ApiJson<BatchRequest>,
) -> Result<Json<BatchResponse>, ApiError> {
    let items = body.laps.into_iter().map(parse_batch_item).collect();
    let entries = service.submit_batch(items).await?;
    Ok(Json(entries.into()))
}

pub async fn leaderboard<R: RaceRepository + 'static>(
    State(service): Service<R>,
    ApiQuery(query): ApiQuery<LeaderboardQuery>,
) -> Result<Json<LeaderboardResponse>, ApiError> {
    let track_id = query
        .track_id
        .filter(|id| !id.is_empty())
        .ok_or_else(|| ApiError::unprocessable("missing_track_id", "track_id is required"))?;
    let updated_after = query
        .updated_after
        .as_deref()
        .map(parse_updated_after)
        .transpose()?;

    let board = service.leaderboard(&track_id, updated_after).await?;
    Ok(Json(board.into()))
}

fn parse_updated_after(raw: &str) -> Result<DateTime<Utc>, ApiError> {
    // Un "+" sin codificar en la URL llega como espacio ("…00:00" de "+00:00").
    let normalized = raw.replace(' ', "+");
    DateTime::parse_from_rfc3339(&normalized)
        .map(|parsed| parsed.with_timezone(&Utc))
        .map_err(|_| {
            ApiError::unprocessable(
                "invalid_updated_after",
                "updated_after must be an RFC 3339 timestamp",
            )
        })
}
