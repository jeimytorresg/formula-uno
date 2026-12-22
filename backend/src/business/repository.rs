//! Puerto de salida de la capa de negocio. El negocio define lo que necesita;
//! `persistence` lo implementa. Así la dependencia apunta hacia el negocio.

use std::future::Future;

use chrono::{DateTime, Utc};

use super::error::RepoError;
use super::model::Lap;

/// Resultado de un intento de inserción atómico.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum InsertOutcome {
    Inserted,
    /// Ya existía una vuelta con ese `id`; se devuelve para comparar datos.
    Existing(Lap),
}

pub trait RaceRepository: Send + Sync {
    fn driver_exists(
        &self,
        driver_id: &str,
    ) -> impl Future<Output = Result<bool, RepoError>> + Send;

    fn track_exists(&self, track_id: &str) -> impl Future<Output = Result<bool, RepoError>> + Send;

    /// Inserta de forma atómica: si dos peticiones con el mismo `id` llegan a
    /// la vez, exactamente una obtiene `Inserted`.
    fn insert_lap(
        &self,
        lap: &Lap,
        received_at: DateTime<Utc>,
    ) -> impl Future<Output = Result<InsertOutcome, RepoError>> + Send;

    /// Todas las vueltas de un circuito. El negocio decide cuál cuenta.
    fn laps_for_track(
        &self,
        track_id: &str,
    ) -> impl Future<Output = Result<Vec<Lap>, RepoError>> + Send;

    /// ¿Hay vueltas del circuito recibidas estrictamente después de `after`?
    fn has_laps_received_after(
        &self,
        track_id: &str,
        after: DateTime<Utc>,
    ) -> impl Future<Output = Result<bool, RepoError>> + Send;
}
