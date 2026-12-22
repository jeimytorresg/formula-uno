//! Reglas de clasificación: función pura, sin E/S, fácil de probar.

use std::collections::HashMap;
use std::collections::hash_map::Entry;

use chrono::{DateTime, Utc};
use uuid::Uuid;

use super::model::{Lap, LeaderboardEntry, POINTS_BY_POSITION};

/// Orden total de las vueltas: más rápida primero; a igualdad de tiempo gana
/// la registrada antes y, como último recurso, el `id` (determinista).
fn rank_key(lap: &Lap) -> (i64, DateTime<Utc>, Uuid) {
    (lap.lap_ms, lap.recorded_at, lap.id)
}

/// Cuenta solo la mejor vuelta de cada piloto y reparte puntos por posición.
pub fn rank(laps: Vec<Lap>) -> Vec<LeaderboardEntry> {
    let mut best: HashMap<String, Lap> = HashMap::new();
    for lap in laps {
        match best.entry(lap.driver_id.clone()) {
            Entry::Occupied(mut current) => {
                if rank_key(&lap) < rank_key(current.get()) {
                    current.insert(lap);
                }
            }
            Entry::Vacant(slot) => {
                slot.insert(lap);
            }
        }
    }

    let mut ordered: Vec<Lap> = best.into_values().collect();
    ordered.sort_by_key(rank_key);

    ordered
        .into_iter()
        .enumerate()
        .map(|(index, lap)| LeaderboardEntry {
            position: u32::try_from(index + 1).unwrap_or(u32::MAX),
            driver_id: lap.driver_id,
            best_lap_ms: lap.lap_ms,
            points: POINTS_BY_POSITION.get(index).copied().unwrap_or(0),
        })
        .collect()
}
