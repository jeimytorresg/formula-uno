//! Formas JSON del contrato HTTP. Separadas del dominio para que cambiar el
//! formato de la API no obligue a tocar las reglas de negocio.

use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::business::model::{
    BatchEntry, BatchInput, BatchOutcome, Lap, Leaderboard, LeaderboardEntry, SubmitOutcome,
};

/// `received_at` no está aquí: lo asigna el servidor y el móvil no la envía.
#[derive(Debug, Deserialize)]
pub struct LapRequest {
    pub id: Uuid,
    pub driver_id: String,
    pub track_id: String,
    pub lap_ms: i64,
    pub recorded_at: DateTime<Utc>,
}

impl From<LapRequest> for Lap {
    fn from(request: LapRequest) -> Self {
        Self {
            id: request.id,
            driver_id: request.driver_id,
            track_id: request.track_id,
            lap_ms: request.lap_ms,
            recorded_at: request.recorded_at,
        }
    }
}

#[derive(Debug, Serialize)]
pub struct LapResponse {
    pub id: Uuid,
    pub status: &'static str,
}

impl LapResponse {
    pub fn new(id: Uuid, outcome: SubmitOutcome) -> Self {
        let status = match outcome {
            SubmitOutcome::Created => "accepted",
            SubmitOutcome::Duplicate => "duplicate",
        };
        Self { id, status }
    }
}

/// Los elementos llegan como JSON crudo para poder rechazar solo el roto
/// en lugar de fallar todo el lote por un UUID mal formado.
#[derive(Debug, Deserialize)]
pub struct BatchRequest {
    pub laps: Vec<serde_json::Value>,
}

pub fn parse_batch_item(raw: serde_json::Value) -> BatchInput {
    let id = raw
        .get("id")
        .and_then(serde_json::Value::as_str)
        .unwrap_or_default()
        .to_string();
    match serde_json::from_value::<LapRequest>(raw) {
        Ok(request) => BatchInput::Valid(request.into()),
        Err(_) => BatchInput::Malformed { id },
    }
}

#[derive(Debug, Serialize)]
pub struct BatchResultDto {
    pub id: String,
    pub status: &'static str,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub reason: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct BatchResponse {
    pub results: Vec<BatchResultDto>,
}

impl From<Vec<BatchEntry>> for BatchResponse {
    fn from(entries: Vec<BatchEntry>) -> Self {
        let results = entries
            .into_iter()
            .map(|entry| {
                let (status, reason) = match entry.outcome {
                    BatchOutcome::Accepted => ("accepted", None),
                    BatchOutcome::Duplicate => ("duplicate", None),
                    BatchOutcome::Rejected { reason } => ("rejected", Some(reason)),
                };
                BatchResultDto {
                    id: entry.id,
                    status,
                    reason,
                }
            })
            .collect();
        Self { results }
    }
}

#[derive(Debug, Deserialize)]
pub struct LeaderboardQuery {
    pub track_id: Option<String>,
    pub updated_after: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct LeaderboardEntryDto {
    pub position: u32,
    pub driver_id: String,
    pub best_lap_ms: i64,
    pub points: u32,
}

impl From<LeaderboardEntry> for LeaderboardEntryDto {
    fn from(entry: LeaderboardEntry) -> Self {
        Self {
            position: entry.position,
            driver_id: entry.driver_id,
            best_lap_ms: entry.best_lap_ms,
            points: entry.points,
        }
    }
}

#[derive(Debug, Serialize)]
pub struct LeaderboardResponse {
    pub track_id: String,
    pub changed: bool,
    pub server_time: DateTime<Utc>,
    pub entries: Vec<LeaderboardEntryDto>,
}

impl From<Leaderboard> for LeaderboardResponse {
    fn from(board: Leaderboard) -> Self {
        Self {
            track_id: board.track_id,
            changed: board.changed,
            server_time: board.server_time,
            entries: board.entries.into_iter().map(Into::into).collect(),
        }
    }
}
