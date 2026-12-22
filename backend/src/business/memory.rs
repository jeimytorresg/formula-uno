//! Repositorio en memoria. Sirve de doble de prueba para `cargo test` sin
//! PostgreSQL, tanto en las pruebas del negocio como en las de HTTP.

use std::collections::{HashMap, HashSet};
use std::sync::Mutex;

use chrono::{DateTime, Utc};
use uuid::Uuid;

use super::error::RepoError;
use super::model::Lap;
use super::repository::{InsertOutcome, RaceRepository};

#[derive(Default)]
struct State {
    laps: HashMap<Uuid, (Lap, DateTime<Utc>)>,
}

pub struct InMemoryRepository {
    drivers: HashSet<String>,
    tracks: HashSet<String>,
    state: Mutex<State>,
}

impl InMemoryRepository {
    pub fn new(drivers: &[&str], tracks: &[&str]) -> Self {
        Self {
            drivers: drivers.iter().map(|d| (*d).to_string()).collect(),
            tracks: tracks.iter().map(|t| (*t).to_string()).collect(),
            state: Mutex::new(State::default()),
        }
    }

    /// Catálogo idéntico al de la migración SQL: `drv-01..drv-12` y 3 circuitos.
    pub fn with_default_catalog() -> Self {
        let drivers: Vec<String> = (1..=12).map(|n| format!("drv-{n:02}")).collect();
        let refs: Vec<&str> = drivers.iter().map(String::as_str).collect();
        Self::new(&refs, &["trk-costa", "trk-montana", "trk-desierto"])
    }

    fn lock(&self) -> Result<std::sync::MutexGuard<'_, State>, RepoError> {
        self.state
            .lock()
            .map_err(|_| RepoError("in-memory state poisoned".to_string()))
    }
}

impl RaceRepository for InMemoryRepository {
    async fn driver_exists(&self, driver_id: &str) -> Result<bool, RepoError> {
        Ok(self.drivers.contains(driver_id))
    }

    async fn track_exists(&self, track_id: &str) -> Result<bool, RepoError> {
        Ok(self.tracks.contains(track_id))
    }

    async fn insert_lap(
        &self,
        lap: &Lap,
        received_at: DateTime<Utc>,
    ) -> Result<InsertOutcome, RepoError> {
        let mut state = self.lock()?;
        if let Some((existing, _)) = state.laps.get(&lap.id) {
            return Ok(InsertOutcome::Existing(existing.clone()));
        }
        state.laps.insert(lap.id, (lap.clone(), received_at));
        Ok(InsertOutcome::Inserted)
    }

    async fn laps_for_track(&self, track_id: &str) -> Result<Vec<Lap>, RepoError> {
        let state = self.lock()?;
        Ok(state
            .laps
            .values()
            .filter(|(lap, _)| lap.track_id == track_id)
            .map(|(lap, _)| lap.clone())
            .collect())
    }

    async fn has_laps_received_after(
        &self,
        track_id: &str,
        after: DateTime<Utc>,
    ) -> Result<bool, RepoError> {
        let state = self.lock()?;
        Ok(state
            .laps
            .values()
            .any(|(lap, received)| lap.track_id == track_id && *received > after))
    }
}
