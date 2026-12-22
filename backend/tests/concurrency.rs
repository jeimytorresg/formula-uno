//! Pruebas contra PostgreSQL real. Están marcadas `#[ignore]` para que
//! `cargo test` siga funcionando sin base de datos. Se ejecutan con:
//!
//!   TEST_DATABASE_URL=postgres://f1:f1@127.0.0.1:5432/f1_test \
//!       cargo test -p f1-backend --test concurrency -- --ignored
//!
//! Usa una base APARTE (p. ej. `f1_test`): inserta vueltas de prueba.

use std::sync::Arc;

use chrono::{DateTime, Utc};
use f1_backend::business::error::DomainError;
use f1_backend::business::model::{Lap, SubmitOutcome};
use f1_backend::business::service::RaceService;
use f1_backend::persistence::{PgRaceRepository, connect_and_migrate};
use sqlx::PgPool;
use uuid::Uuid;

const CONCURRENT_REQUESTS: usize = 32;

async fn setup() -> (Arc<RaceService<PgRaceRepository>>, PgPool) {
    let url = std::env::var("TEST_DATABASE_URL")
        .expect("define TEST_DATABASE_URL para ejecutar estas pruebas");
    let pool = connect_and_migrate(&url)
        .await
        .expect("conexión a PostgreSQL");
    let service = Arc::new(RaceService::new(PgRaceRepository::new(pool.clone())));
    (service, pool)
}

fn lap(id: Uuid, lap_ms: i64, recorded_at: DateTime<Utc>) -> Lap {
    Lap {
        id,
        driver_id: "drv-01".to_string(),
        track_id: "trk-costa".to_string(),
        lap_ms,
        recorded_at,
    }
}

async fn rows_with_id(pool: &PgPool, id: Uuid) -> i64 {
    sqlx::query_scalar("SELECT count(*) FROM laps WHERE id = $1")
        .bind(id)
        .fetch_one(pool)
        .await
        .expect("contar filas")
}

#[tokio::test(flavor = "multi_thread", worker_threads = 8)]
#[ignore = "necesita PostgreSQL (TEST_DATABASE_URL)"]
async fn simultaneous_identical_submissions_store_exactly_one_lap() {
    let (service, pool) = setup().await;
    let id = Uuid::new_v4();
    let same = lap(id, 70_000, Utc::now());

    let tasks: Vec<_> = (0..CONCURRENT_REQUESTS)
        .map(|_| {
            let service = Arc::clone(&service);
            let lap = same.clone();
            tokio::spawn(async move { service.submit_lap(lap).await })
        })
        .collect();

    let mut created = 0;
    let mut duplicates = 0;
    for task in tasks {
        match task.await.expect("la tarea no debe entrar en pánico") {
            Ok(SubmitOutcome::Created) => created += 1,
            Ok(SubmitOutcome::Duplicate) => duplicates += 1,
            Err(error) => panic!("error inesperado: {error}"),
        }
    }

    assert_eq!(created, 1, "exactamente una petición debe crear la vuelta");
    assert_eq!(duplicates, CONCURRENT_REQUESTS - 1);
    assert_eq!(rows_with_id(&pool, id).await, 1);
}

#[tokio::test(flavor = "multi_thread", worker_threads = 8)]
#[ignore = "necesita PostgreSQL (TEST_DATABASE_URL)"]
async fn simultaneous_submissions_with_different_data_never_overwrite() {
    let (service, pool) = setup().await;
    let id = Uuid::new_v4();
    let recorded_at = Utc::now();

    // Mitad de las peticiones lleva 70 000 ms y la otra mitad 65 000 ms.
    let tasks: Vec<_> = (0..CONCURRENT_REQUESTS)
        .map(|n| {
            let service = Arc::clone(&service);
            let lap = lap(id, if n % 2 == 0 { 70_000 } else { 65_000 }, recorded_at);
            tokio::spawn(async move { service.submit_lap(lap).await })
        })
        .collect();

    let (mut created, mut duplicates, mut conflicts) = (0, 0, 0);
    for task in tasks {
        match task.await.expect("la tarea no debe entrar en pánico") {
            Ok(SubmitOutcome::Created) => created += 1,
            Ok(SubmitOutcome::Duplicate) => duplicates += 1,
            Err(DomainError::IdConflict) => conflicts += 1,
            Err(error) => panic!("error inesperado: {error}"),
        }
    }

    assert_eq!(created, 1);
    assert_eq!(created + duplicates + conflicts, CONCURRENT_REQUESTS);
    // Ganó una de las dos variantes; las de la otra deben haber sido conflictos.
    assert_eq!(
        conflicts,
        CONCURRENT_REQUESTS / 2,
        "la mitad llevaba otros datos"
    );
    assert_eq!(rows_with_id(&pool, id).await, 1);
}
