//! Errores propios del dominio. La capa de presentación decide qué código
//! HTTP corresponde a cada uno; aquí solo se describe qué salió mal.

use thiserror::Error;

use super::model::{MAX_BATCH_SIZE, MIN_LAP_MS};

/// Fallo de infraestructura reportado por un repositorio. Es opaco a propósito:
/// el negocio no necesita saber si fue SQL, red o disco.
#[derive(Debug, Error, PartialEq, Eq)]
#[error("repository error: {0}")]
pub struct RepoError(pub String);

#[derive(Debug, Error, PartialEq, Eq)]
pub enum DomainError {
    #[error("lap_ms must be greater than {MIN_LAP_MS}")]
    LapTooFast,
    #[error("unknown driver")]
    UnknownDriver,
    #[error("unknown track")]
    UnknownTrack,
    #[error("a lap with this id already exists with different data")]
    IdConflict,
    #[error("a batch must contain between 1 and {MAX_BATCH_SIZE} laps")]
    InvalidBatchSize,
    #[error("track not found")]
    TrackNotFound,
    #[error(transparent)]
    Repository(#[from] RepoError),
}

impl DomainError {
    /// Código estable y legible por máquina. Se reutiliza como `reason` en la
    /// respuesta de `/sync/batch`, así que forma parte del contrato con el móvil.
    pub fn code(&self) -> &'static str {
        match self {
            Self::LapTooFast => "lap_too_fast",
            Self::UnknownDriver => "unknown_driver",
            Self::UnknownTrack => "unknown_track",
            Self::IdConflict => "id_conflict",
            Self::InvalidBatchSize => "invalid_batch_size",
            Self::TrackNotFound => "track_not_found",
            Self::Repository(_) => "internal_error",
        }
    }
}
