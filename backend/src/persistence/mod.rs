//! Capa de persistencia: implementa los puertos de `business` con PostgreSQL.

mod pg;

pub use pg::{PgRaceRepository, connect_and_migrate};
