//! Casos de uso. Aquí viven las reglas; esta capa no conoce el framework web ni el driver SQL.

use chrono::{DateTime, Duration, SubsecRound, Utc};

use super::error::DomainError;
use super::model::{
    BatchEntry, BatchInput, BatchOutcome, Lap, Leaderboard, MAX_BATCH_SIZE, MIN_LAP_MS,
    SERVER_TIME_MARGIN_SECS, SubmitOutcome,
};
use super::ranking::rank;
use super::repository::{InsertOutcome, RaceRepository};

pub struct RaceService<R> {
    repo: R,
}

impl<R: RaceRepository> RaceService<R> {
    pub fn new(repo: R) -> Self {
        Self { repo }
    }

    /// Registra una vuelta de forma idempotente por `id`.
    pub async fn submit_lap(&self, lap: Lap) -> Result<SubmitOutcome, DomainError> {
        // PostgreSQL guarda microsegundos; el móvil puede mandar más precisión.
        // Normalizar aquí evita que un reenvío idéntico parezca "datos distintos".
        let lap = Lap {
            recorded_at: lap.recorded_at.trunc_subsecs(6),
            ..lap
        };

        if lap.lap_ms <= MIN_LAP_MS {
            return Err(DomainError::LapTooFast);
        }
        if !self.repo.driver_exists(&lap.driver_id).await? {
            return Err(DomainError::UnknownDriver);
        }
        if !self.repo.track_exists(&lap.track_id).await? {
            return Err(DomainError::UnknownTrack);
        }

        match self.repo.insert_lap(&lap, Utc::now()).await? {
            InsertOutcome::Inserted => Ok(SubmitOutcome::Created),
            InsertOutcome::Existing(previous) if previous == lap => Ok(SubmitOutcome::Duplicate),
            InsertOutcome::Existing(_) => Err(DomainError::IdConflict),
        }
    }

    /// Procesa un lote. Una vuelta inválida no cancela las demás; solo un fallo
    /// de infraestructura aborta el lote (reenviarlo es seguro por idempotencia).
    pub async fn submit_batch(
        &self,
        items: Vec<BatchInput>,
    ) -> Result<Vec<BatchEntry>, DomainError> {
        if items.is_empty() || items.len() > MAX_BATCH_SIZE {
            return Err(DomainError::InvalidBatchSize);
        }

        let mut results = Vec::with_capacity(items.len());
        for item in items {
            let entry = match item {
                BatchInput::Malformed { id } => BatchEntry {
                    id,
                    outcome: BatchOutcome::Rejected {
                        reason: "invalid_payload".to_string(),
                    },
                },
                BatchInput::Valid(lap) => {
                    let id = lap.id.to_string();
                    let outcome = match self.submit_lap(lap).await {
                        Ok(SubmitOutcome::Created) => BatchOutcome::Accepted,
                        Ok(SubmitOutcome::Duplicate) => BatchOutcome::Duplicate,
                        Err(DomainError::Repository(error)) => {
                            return Err(DomainError::Repository(error));
                        }
                        Err(rule) => BatchOutcome::Rejected {
                            reason: rule.code().to_string(),
                        },
                    };
                    BatchEntry { id, outcome }
                }
            };
            results.push(entry);
        }
        Ok(results)
    }

    /// Clasificación de un circuito. Si nada cambió desde `updated_after`
    /// devuelve `changed = false` sin entradas; si cambió algo, la tabla
    /// completa, porque una sola vuelta puede mover a todos los pilotos.
    pub async fn leaderboard(
        &self,
        track_id: &str,
        updated_after: Option<DateTime<Utc>>,
    ) -> Result<Leaderboard, DomainError> {
        // Se toma ANTES de consultar: una vuelta que entre durante la consulta
        // tendrá `received_at` posterior y aparecerá en la siguiente sincronización.
        let server_time = Utc::now() - Duration::seconds(SERVER_TIME_MARGIN_SECS);

        if !self.repo.track_exists(track_id).await? {
            return Err(DomainError::TrackNotFound);
        }

        let changed = match updated_after {
            None => true,
            Some(after) => self.repo.has_laps_received_after(track_id, after).await?,
        };

        let entries = if changed {
            rank(self.repo.laps_for_track(track_id).await?)
        } else {
            Vec::new()
        };

        Ok(Leaderboard {
            track_id: track_id.to_string(),
            changed,
            server_time,
            entries,
        })
    }
}

#[cfg(test)]
mod tests {
    use chrono::TimeZone;
    use uuid::Uuid;

    use super::*;
    use crate::business::memory::InMemoryRepository;

    fn service() -> RaceService<InMemoryRepository> {
        RaceService::new(InMemoryRepository::with_default_catalog())
    }

    fn at(seconds: i64) -> DateTime<Utc> {
        Utc.timestamp_opt(1_800_000_000 + seconds, 0).unwrap()
    }

    fn lap(driver: &str, lap_ms: i64, recorded: i64) -> Lap {
        Lap {
            id: Uuid::new_v4(),
            driver_id: driver.to_string(),
            track_id: "trk-costa".to_string(),
            lap_ms,
            recorded_at: at(recorded),
        }
    }

    #[tokio::test]
    async fn lap_ms_limit_is_exclusive() {
        let svc = service();
        assert_eq!(
            svc.submit_lap(lap("drv-01", 40_000, 0)).await,
            Err(DomainError::LapTooFast)
        );
        assert_eq!(
            svc.submit_lap(lap("drv-01", 40_001, 0)).await,
            Ok(SubmitOutcome::Created)
        );
    }

    #[tokio::test]
    async fn unknown_driver_and_track_are_rejected() {
        let svc = service();
        assert_eq!(
            svc.submit_lap(lap("drv-99", 70_000, 0)).await,
            Err(DomainError::UnknownDriver)
        );
        let mut bad_track = lap("drv-01", 70_000, 0);
        bad_track.track_id = "trk-luna".to_string();
        assert_eq!(
            svc.submit_lap(bad_track).await,
            Err(DomainError::UnknownTrack)
        );
    }

    #[tokio::test]
    async fn identical_resend_is_duplicate_and_not_stored_twice() {
        let svc = service();
        let first = lap("drv-01", 70_000, 0);
        assert_eq!(
            svc.submit_lap(first.clone()).await,
            Ok(SubmitOutcome::Created)
        );
        assert_eq!(svc.submit_lap(first).await, Ok(SubmitOutcome::Duplicate));

        let board = svc.leaderboard("trk-costa", None).await.unwrap();
        assert_eq!(board.entries.len(), 1);
    }

    #[tokio::test]
    async fn resend_with_sub_microsecond_precision_is_still_duplicate() {
        let svc = service();
        let mut first = lap("drv-01", 70_000, 0);
        first.recorded_at += Duration::nanoseconds(123);
        assert_eq!(
            svc.submit_lap(first.clone()).await,
            Ok(SubmitOutcome::Created)
        );
        assert_eq!(svc.submit_lap(first).await, Ok(SubmitOutcome::Duplicate));
    }

    #[tokio::test]
    async fn resend_with_different_data_is_a_conflict() {
        let svc = service();
        let first = lap("drv-01", 70_000, 0);
        svc.submit_lap(first.clone()).await.unwrap();

        let altered = Lap {
            lap_ms: 65_000,
            ..first
        };
        assert_eq!(svc.submit_lap(altered).await, Err(DomainError::IdConflict));
    }

    #[tokio::test]
    async fn batch_reports_each_lap_independently() {
        let svc = service();
        let existing = lap("drv-01", 70_000, 0);
        svc.submit_lap(existing.clone()).await.unwrap();

        let fresh = lap("drv-02", 71_000, 1);
        let too_fast = lap("drv-03", 10_000, 2);
        let ghost = lap("drv-77", 70_000, 3);
        let results = svc
            .submit_batch(vec![
                BatchInput::Valid(fresh.clone()),
                BatchInput::Valid(existing.clone()),
                BatchInput::Valid(too_fast.clone()),
                BatchInput::Valid(ghost),
                BatchInput::Malformed {
                    id: "not-a-uuid".to_string(),
                },
            ])
            .await
            .unwrap();

        let outcomes: Vec<_> = results.iter().map(|r| r.outcome.clone()).collect();
        assert_eq!(
            outcomes,
            vec![
                BatchOutcome::Accepted,
                BatchOutcome::Duplicate,
                BatchOutcome::Rejected {
                    reason: "lap_too_fast".into()
                },
                BatchOutcome::Rejected {
                    reason: "unknown_driver".into()
                },
                BatchOutcome::Rejected {
                    reason: "invalid_payload".into()
                },
            ]
        );
        assert_eq!(results[0].id, fresh.id.to_string());
        assert_eq!(results[4].id, "not-a-uuid");
    }

    #[tokio::test]
    async fn sending_the_same_batch_twice_creates_no_duplicates() {
        let svc = service();
        let laps: Vec<Lap> = (1..=3)
            .map(|n| lap(&format!("drv-0{n}"), 70_000 + n, n))
            .collect();
        let batch = || {
            laps.iter()
                .cloned()
                .map(BatchInput::Valid)
                .collect::<Vec<_>>()
        };

        svc.submit_batch(batch()).await.unwrap();
        let second = svc.submit_batch(batch()).await.unwrap();

        assert!(second.iter().all(|r| r.outcome == BatchOutcome::Duplicate));
        let board = svc.leaderboard("trk-costa", None).await.unwrap();
        assert_eq!(board.entries.len(), 3);
    }

    #[tokio::test]
    async fn batch_size_must_be_between_1_and_500() {
        let svc = service();
        assert_eq!(
            svc.submit_batch(Vec::new()).await,
            Err(DomainError::InvalidBatchSize)
        );
        let too_many: Vec<BatchInput> = (0..=MAX_BATCH_SIZE)
            .map(|_| BatchInput::Valid(lap("drv-01", 70_000, 0)))
            .collect();
        assert_eq!(
            svc.submit_batch(too_many).await,
            Err(DomainError::InvalidBatchSize)
        );
    }

    #[tokio::test]
    async fn leaderboard_counts_only_each_drivers_best_lap() {
        let svc = service();
        svc.submit_lap(lap("drv-01", 72_000, 0)).await.unwrap();
        svc.submit_lap(lap("drv-01", 70_000, 1)).await.unwrap();
        svc.submit_lap(lap("drv-02", 71_000, 2)).await.unwrap();

        let board = svc.leaderboard("trk-costa", None).await.unwrap();
        let rows: Vec<_> = board
            .entries
            .iter()
            .map(|e| (e.position, e.driver_id.as_str(), e.best_lap_ms, e.points))
            .collect();
        assert_eq!(
            rows,
            vec![(1, "drv-01", 70_000, 25), (2, "drv-02", 71_000, 18)]
        );
    }

    #[tokio::test]
    async fn ties_are_broken_by_older_recorded_at_then_id() {
        let svc = service();
        let late = lap("drv-01", 70_000, 100);
        let early = lap("drv-02", 70_000, 50);
        svc.submit_lap(late).await.unwrap();
        svc.submit_lap(early).await.unwrap();

        let board = svc.leaderboard("trk-costa", None).await.unwrap();
        assert_eq!(board.entries[0].driver_id, "drv-02");

        // Mismo tiempo y mismo instante: decide el id, de forma determinista.
        let svc = service();
        let mut a = lap("drv-01", 70_000, 10);
        let mut b = lap("drv-02", 70_000, 10);
        a.id = Uuid::from_u128(2);
        b.id = Uuid::from_u128(1);
        svc.submit_lap(a).await.unwrap();
        svc.submit_lap(b).await.unwrap();
        let board = svc.leaderboard("trk-costa", None).await.unwrap();
        assert_eq!(board.entries[0].driver_id, "drv-02");
    }

    #[tokio::test]
    async fn eleventh_place_gets_zero_points() {
        let svc = service();
        for n in 1..=12 {
            let driver = format!("drv-{n:02}");
            svc.submit_lap(lap(&driver, 70_000 + n * 100, n))
                .await
                .unwrap();
        }
        let board = svc.leaderboard("trk-costa", None).await.unwrap();
        let points: Vec<u32> = board.entries.iter().map(|e| e.points).collect();
        assert_eq!(points, vec![25, 18, 15, 12, 10, 8, 6, 4, 2, 1, 0, 0]);
        assert_eq!(board.entries[10].position, 11);
    }

    #[tokio::test]
    async fn leaderboard_reports_no_change_when_nothing_is_newer() {
        let svc = service();
        svc.submit_lap(lap("drv-01", 70_000, 0)).await.unwrap();

        let future = Utc::now() + Duration::hours(1);
        let unchanged = svc.leaderboard("trk-costa", Some(future)).await.unwrap();
        assert!(!unchanged.changed);
        assert!(unchanged.entries.is_empty());

        let past = Utc::now() - Duration::hours(1);
        let changed = svc.leaderboard("trk-costa", Some(past)).await.unwrap();
        assert!(changed.changed);
        assert_eq!(changed.entries.len(), 1);
    }

    #[tokio::test]
    async fn server_time_is_taken_with_a_safety_margin() {
        let svc = service();
        let before = Utc::now();
        let board = svc.leaderboard("trk-costa", None).await.unwrap();
        assert!(
            board.server_time
                <= before - Duration::seconds(SERVER_TIME_MARGIN_SECS) + Duration::seconds(1)
        );
    }

    #[tokio::test]
    async fn leaderboard_of_unknown_track_is_not_found() {
        let svc = service();
        assert_eq!(
            svc.leaderboard("trk-luna", None).await,
            Err(DomainError::TrackNotFound)
        );
    }
}
