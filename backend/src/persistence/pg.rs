//! Se usa `sqlx::query` (no las macros `query!`) para que el proyecto compile
//! sin una base de datos activa.

use chrono::{DateTime, Utc};
use sqlx::postgres::PgPoolOptions;
use sqlx::{PgPool, Row, postgres::PgRow};
use uuid::Uuid;

use crate::business::error::RepoError;
use crate::business::model::Lap;
use crate::business::repository::{InsertOutcome, RaceRepository};

fn repo_err(error: sqlx::Error) -> RepoError {
    RepoError(error.to_string())
}

fn lap_from_row(row: &PgRow) -> Result<Lap, sqlx::Error> {
    Ok(Lap {
        id: row.try_get("id")?,
        driver_id: row.try_get("driver_id")?,
        track_id: row.try_get("track_id")?,
        lap_ms: row.try_get("lap_ms")?,
        recorded_at: row.try_get("recorded_at")?,
    })
}

/// Abre el pool y aplica las migraciones pendientes.
pub async fn connect_and_migrate(database_url: &str) -> Result<PgPool, sqlx::Error> {
    let pool = PgPoolOptions::new()
        .max_connections(10)
        .connect(database_url)
        .await?;
    sqlx::migrate!("./migrations").run(&pool).await?;
    Ok(pool)
}

#[derive(Clone)]
pub struct PgRaceRepository {
    pool: PgPool,
}

impl PgRaceRepository {
    pub fn new(pool: PgPool) -> Self {
        Self { pool }
    }
}

impl RaceRepository for PgRaceRepository {
    async fn driver_exists(&self, driver_id: &str) -> Result<bool, RepoError> {
        sqlx::query_scalar("SELECT EXISTS (SELECT 1 FROM drivers WHERE id = $1)")
            .bind(driver_id)
            .fetch_one(&self.pool)
            .await
            .map_err(repo_err)
    }

    async fn track_exists(&self, track_id: &str) -> Result<bool, RepoError> {
        sqlx::query_scalar("SELECT EXISTS (SELECT 1 FROM tracks WHERE id = $1)")
            .bind(track_id)
            .fetch_one(&self.pool)
            .await
            .map_err(repo_err)
    }

    async fn insert_lap(
        &self,
        lap: &Lap,
        received_at: DateTime<Utc>,
    ) -> Result<InsertOutcome, RepoError> {
        // La unicidad la garantiza la clave primaria: dos envíos simultáneos
        // del mismo id no pueden insertar ambos, sin necesidad de transacción.
        let inserted = sqlx::query(
            "INSERT INTO laps (id, driver_id, track_id, lap_ms, recorded_at, received_at) \
             VALUES ($1, $2, $3, $4, $5, $6) ON CONFLICT (id) DO NOTHING",
        )
        .bind(lap.id)
        .bind(&lap.driver_id)
        .bind(&lap.track_id)
        .bind(lap.lap_ms)
        .bind(lap.recorded_at)
        .bind(received_at)
        .execute(&self.pool)
        .await
        .map_err(repo_err)?;

        if inserted.rows_affected() == 1 {
            return Ok(InsertOutcome::Inserted);
        }

        let row = sqlx::query(
            "SELECT id, driver_id, track_id, lap_ms, recorded_at FROM laps WHERE id = $1",
        )
        .bind::<Uuid>(lap.id)
        .fetch_one(&self.pool)
        .await
        .map_err(repo_err)?;
        Ok(InsertOutcome::Existing(
            lap_from_row(&row).map_err(repo_err)?,
        ))
    }

    async fn laps_for_track(&self, track_id: &str) -> Result<Vec<Lap>, RepoError> {
        let rows = sqlx::query(
            "SELECT id, driver_id, track_id, lap_ms, recorded_at FROM laps WHERE track_id = $1",
        )
        .bind(track_id)
        .fetch_all(&self.pool)
        .await
        .map_err(repo_err)?;
        rows.iter()
            .map(lap_from_row)
            .collect::<Result<Vec<_>, _>>()
            .map_err(repo_err)
    }

    async fn has_laps_received_after(
        &self,
        track_id: &str,
        after: DateTime<Utc>,
    ) -> Result<bool, RepoError> {
        sqlx::query_scalar(
            "SELECT EXISTS (SELECT 1 FROM laps WHERE track_id = $1 AND received_at > $2)",
        )
        .bind(track_id)
        .bind(after)
        .fetch_one(&self.pool)
        .await
        .map_err(repo_err)
    }
}
