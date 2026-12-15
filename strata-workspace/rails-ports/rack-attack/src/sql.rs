//! The Postgres counter store (feature `sql-postgres`).
//!
//! Fixed windows counted in one shared table, so every process and every
//! node shares the same limits — the Postgres answer to rack-attack's Redis
//! counters. Timestamps are stored as Unix milliseconds (`BIGINT`), so the
//! store needs no date/time crate.
//!
//! Create the table once (the DDL is idempotent):
//!
//! ```no_run
//! use rack_attack::sql::PgCounterStore;
//!
//! # async fn setup() {
//! let pool = sqlx::PgPool::connect("postgres://localhost/rack_attack")
//!     .await
//!     .expect("connect");
//! let store = PgCounterStore::new(pool);
//! store.create_table().await.expect("create table");
//! # }
//! ```
//!
//! The contract test at the bottom of this module is `#[ignore]`d because it
//! needs a live server. Point `RACK_ATTACK_POSTGRES_URL` at a throwaway
//! database and run `cargo test --features sql-postgres -- --ignored`.

use sqlx::{PgPool, Row};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use crate::{Counter, CounterStore, StoreError};

/// Idempotent DDL for the counter table. Run once at startup (or from a
/// migration) before the first increment.
pub const COUNTER_TABLE_DDL: &str = "CREATE TABLE IF NOT EXISTS rate_limit_counters (
    key TEXT PRIMARY KEY,
    count BIGINT NOT NULL,
    expires_ms BIGINT NOT NULL
)";

/// One atomic upsert: insert a fresh window, or extend the live one, or
/// replace an expired one. The `expires_ms <= now` branch is what resets a
/// window whose time has run out.
const INCREMENT_SQL: &str = "INSERT INTO rate_limit_counters (key, count, expires_ms)
VALUES ($1, 1, $2)
ON CONFLICT (key) DO UPDATE SET
    count = CASE
        WHEN rate_limit_counters.expires_ms <= $3 THEN 1
        ELSE rate_limit_counters.count + 1
    END,
    expires_ms = CASE
        WHEN rate_limit_counters.expires_ms <= $3 THEN $2
        ELSE rate_limit_counters.expires_ms
    END
RETURNING count, expires_ms";

const GET_SQL: &str = "SELECT count, expires_ms FROM rate_limit_counters
WHERE key = $1 AND expires_ms > $2";

const RESET_SQL: &str = "DELETE FROM rate_limit_counters WHERE key = $1";

/// A [`CounterStore`] backed by one Postgres table.
///
/// Every increment is a single atomic upsert, so limits hold across
/// processes and restarts. The pool is the caller's; this crate never opens
/// connections of its own.
#[derive(Debug, Clone)]
pub struct PgCounterStore {
    pool: PgPool,
}

impl PgCounterStore {
    /// Wraps an existing pool.
    pub fn new(pool: PgPool) -> Self {
        Self { pool }
    }

    /// Creates the counter table if it does not exist yet.
    pub async fn create_table(&self) -> Result<(), StoreError> {
        sqlx::query(COUNTER_TABLE_DDL)
            .execute(&self.pool)
            .await
            .map_err(StoreError::from)?;
        Ok(())
    }
}

#[async_trait::async_trait]
impl CounterStore for PgCounterStore {
    async fn increment(
        &self,
        key: &str,
        period: Duration,
        now: SystemTime,
    ) -> Result<Counter, StoreError> {
        let expires_ms = to_millis(advance(now, period));
        let row = sqlx::query(INCREMENT_SQL)
            .bind(key)
            .bind(expires_ms)
            .bind(to_millis(now))
            .fetch_one(&self.pool)
            .await
            .map_err(StoreError::from)?;
        Ok(Counter {
            count: read_count(&row)?,
            reset_at: from_millis(read_expires(&row)?),
        })
    }

    async fn get(&self, key: &str, now: SystemTime) -> Result<Option<Counter>, StoreError> {
        let row = sqlx::query(GET_SQL)
            .bind(key)
            .bind(to_millis(now))
            .fetch_optional(&self.pool)
            .await
            .map_err(StoreError::from)?;
        row.map(|row| {
            Ok(Counter {
                count: read_count(&row)?,
                reset_at: from_millis(read_expires(&row)?),
            })
        })
        .transpose()
    }

    async fn reset(&self, key: &str) -> Result<(), StoreError> {
        sqlx::query(RESET_SQL)
            .bind(key)
            .execute(&self.pool)
            .await
            .map_err(StoreError::from)?;
        Ok(())
    }
}

fn read_count(row: &sqlx::postgres::PgRow) -> Result<u64, StoreError> {
    let count: i64 = row.try_get("count").map_err(StoreError::from)?;
    u64::try_from(count).map_err(|_| StoreError::Backend("count went negative".to_owned()))
}

fn read_expires(row: &sqlx::postgres::PgRow) -> Result<i64, StoreError> {
    row.try_get("expires_ms").map_err(StoreError::from)
}

fn advance(time: SystemTime, duration: Duration) -> SystemTime {
    time.checked_add(duration).unwrap_or(time)
}

fn to_millis(time: SystemTime) -> i64 {
    match time.duration_since(UNIX_EPOCH) {
        Ok(duration) => i64::try_from(duration.as_millis()).unwrap_or(i64::MAX),
        Err(_) => i64::MIN,
    }
}

fn from_millis(millis: i64) -> SystemTime {
    UNIX_EPOCH + Duration::from_millis(u64::try_from(millis).unwrap_or(0))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn at(secs: u64) -> SystemTime {
        UNIX_EPOCH + Duration::from_secs(secs)
    }

    #[tokio::test]
    #[ignore = "requires RACK_ATTACK_POSTGRES_URL pointing at a throwaway database"]
    async fn postgres_round_trip() {
        let url = std::env::var("RACK_ATTACK_POSTGRES_URL")
            .expect("set RACK_ATTACK_POSTGRES_URL to a throwaway database URL");
        let pool = PgPool::connect(&url).await.expect("connect");
        let store = PgCounterStore::new(pool);
        store.create_table().await.expect("create table");

        let period = Duration::from_secs(60);
        let first = store
            .increment("test:key", period, at(0))
            .await
            .expect("increment");
        assert_eq!(first.count, 1);

        let second = store
            .increment("test:key", period, at(10))
            .await
            .expect("increment");
        assert_eq!(second.count, 2);

        let current = store
            .get("test:key", at(20))
            .await
            .expect("get")
            .expect("live window");
        assert_eq!(current.count, 2);

        store.reset("test:key").await.expect("reset");
        assert!(store.get("test:key", at(20)).await.expect("get").is_none());
    }
}
