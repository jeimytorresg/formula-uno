//! Tipos del dominio y constantes de las reglas del juego.
//! No dependen de HTTP ni de SQL: por eso viven en la capa de negocio.

use chrono::{DateTime, Utc};
use uuid::Uuid;

/// Una vuelta más rápida que esto se considera imposible (trampa o dato corrupto).
pub const MIN_LAP_MS: i64 = 40_000;

/// Máximo de vueltas aceptadas en un único `POST /sync/batch`.
pub const MAX_BATCH_SIZE: usize = 500;

/// Puntos estilo F1 por posición (1.º a 10.º). Desde el 11.º no hay puntos.
pub const POINTS_BY_POSITION: [u32; 10] = [25, 18, 15, 12, 10, 8, 6, 4, 2, 1];

/// Margen que se resta a `server_time` para no perder vueltas que se estén
/// confirmando en el mismo instante en que se consulta la clasificación.
pub const SERVER_TIME_MARGIN_SECS: i64 = 5;

/// Vuelta tal y como la envía el móvil. `received_at` no forma parte del
/// dominio de entrada: lo asigna el servidor al guardar.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Lap {
    pub id: Uuid,
    pub driver_id: String,
    pub track_id: String,
    pub lap_ms: i64,
    pub recorded_at: DateTime<Utc>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LeaderboardEntry {
    pub position: u32,
    pub driver_id: String,
    pub best_lap_ms: i64,
    pub points: u32,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Leaderboard {
    pub track_id: String,
    pub changed: bool,
    pub server_time: DateTime<Utc>,
    pub entries: Vec<LeaderboardEntry>,
}

/// Resultado de registrar una vuelta individual.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SubmitOutcome {
    Created,
    Duplicate,
}

/// Elemento de un lote: puede haber llegado ya roto desde la capa HTTP
/// (UUID mal formado, campo ausente…). Se conserva el `id` textual para
/// poder responder "esta vuelta concreta fue rechazada".
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum BatchInput {
    Valid(Lap),
    Malformed { id: String },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum BatchOutcome {
    Accepted,
    Duplicate,
    Rejected { reason: String },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BatchEntry {
    pub id: String,
    pub outcome: BatchOutcome,
}
