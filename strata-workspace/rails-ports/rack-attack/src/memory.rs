//! The in-memory counter store.
//!
//! Fixed windows counted in one process. This is the store the built-in tests
//! and single-process deployments use; a multi-process deployment should use
//! the Postgres store (or implement [`crate::CounterStore`] against its own
//! adapter) so counters are shared.

use std::collections::HashMap;
use std::sync::Mutex;
use std::time::{Duration, SystemTime};

use crate::{advance, Counter, CounterStore, StoreError};

#[derive(Debug)]
struct Entry {
    window_start: SystemTime,
    period: Duration,
    count: u64,
}

impl Entry {
    fn live(&self, now: SystemTime) -> bool {
        advance(self.window_start, self.period) > now
    }
}

/// A [`CounterStore`] held in one process, behind one mutex.
///
/// Increment, get and reset are exact: no request slips past the limit while
/// the store is healthy, because every increment is serialized. Expired
/// windows are replaced lazily on access; [`MemoryStore::prune`] drops them
/// eagerly when a caller wants the memory back.
///
/// ```
/// use rack_attack::CounterStore;
/// use rack_attack::memory::MemoryStore;
/// use std::time::{Duration, SystemTime};
///
/// let store = MemoryStore::new();
/// let now = SystemTime::UNIX_EPOCH;
/// let runtime = tokio::runtime::Runtime::new().unwrap();
///
/// let counter = runtime
///     .block_on(store.increment("api:198.51.100.7", Duration::from_secs(60), now))
///     .unwrap();
/// assert_eq!(counter.count, 1);
///
/// let again = runtime
///     .block_on(store.increment("api:198.51.100.7", Duration::from_secs(60), now))
///     .unwrap();
/// assert_eq!(again.count, 2);
/// ```
#[derive(Debug, Default)]
pub struct MemoryStore {
    entries: Mutex<HashMap<String, Entry>>,
}

impl MemoryStore {
    /// An empty store.
    pub fn new() -> Self {
        Self::default()
    }

    /// How many keys currently have an entry (live or expired).
    pub fn len(&self) -> usize {
        self.lock().len()
    }

    /// Whether [`MemoryStore::len`] is zero.
    pub fn is_empty(&self) -> bool {
        self.len() == 0
    }

    /// Drops entries whose window has ended, and returns how many were
    /// dropped. Callers that serve long-lived traffic should prune
    /// periodically; the store never spawns its own task.
    pub fn prune(&self, now: SystemTime) -> usize {
        let mut entries = self.lock();
        let before = entries.len();
        entries.retain(|_, entry| entry.live(now));
        before - entries.len()
    }

    fn lock(&self) -> std::sync::MutexGuard<'_, HashMap<String, Entry>> {
        // A poisoned lock only happens if a task panicked while holding it;
        // the map itself stays consistent, so recover rather than fail.
        self.entries
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
    }
}

#[async_trait::async_trait]
impl CounterStore for MemoryStore {
    async fn increment(
        &self,
        key: &str,
        period: Duration,
        now: SystemTime,
    ) -> Result<Counter, StoreError> {
        let mut entries = self.lock();
        if let Some(entry) = entries.get_mut(key).filter(|entry| entry.live(now)) {
            entry.count += 1;
            return Ok(Counter {
                count: entry.count,
                reset_at: advance(entry.window_start, entry.period),
            });
        }
        entries.insert(
            key.to_owned(),
            Entry {
                window_start: now,
                period,
                count: 1,
            },
        );
        Ok(Counter {
            count: 1,
            reset_at: advance(now, period),
        })
    }

    async fn get(&self, key: &str, now: SystemTime) -> Result<Option<Counter>, StoreError> {
        Ok(self
            .lock()
            .get(key)
            .filter(|entry| entry.live(now))
            .map(|entry| Counter {
                count: entry.count,
                reset_at: advance(entry.window_start, entry.period),
            }))
    }

    async fn reset(&self, key: &str) -> Result<(), StoreError> {
        self.lock().remove(key);
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::UNIX_EPOCH;

    fn at(secs: u64) -> SystemTime {
        UNIX_EPOCH + Duration::from_secs(secs)
    }

    #[tokio::test]
    async fn counts_within_one_window() {
        let store = MemoryStore::new();
        let period = Duration::from_secs(60);
        let first = store.increment("k", period, at(0)).await.unwrap();
        let second = store.increment("k", period, at(30)).await.unwrap();
        assert_eq!(first.count, 1);
        assert_eq!(second.count, 2);
        assert_eq!(second.reset_at, at(60));
    }

    #[tokio::test]
    async fn window_elapses_and_resets() {
        let store = MemoryStore::new();
        let period = Duration::from_secs(60);
        store.increment("k", period, at(0)).await.unwrap();
        store.increment("k", period, at(30)).await.unwrap();
        // The window ended at t=60; a request at t=90 starts a fresh window.
        let fresh = store.increment("k", period, at(90)).await.unwrap();
        assert_eq!(fresh.count, 1);
        assert_eq!(fresh.reset_at, at(150));
    }

    #[tokio::test]
    async fn keys_are_isolated() {
        let store = MemoryStore::new();
        let period = Duration::from_secs(60);
        store.increment("a", period, at(0)).await.unwrap();
        let b = store.increment("b", period, at(0)).await.unwrap();
        assert_eq!(b.count, 1);
    }

    #[tokio::test]
    async fn get_and_reset() {
        let store = MemoryStore::new();
        let period = Duration::from_secs(60);
        store.increment("k", period, at(0)).await.unwrap();
        store.increment("k", period, at(10)).await.unwrap();
        let current = store.get("k", at(20)).await.unwrap().unwrap();
        assert_eq!(current.count, 2);
        store.reset("k").await.unwrap();
        assert!(store.get("k", at(20)).await.unwrap().is_none());
    }

    #[tokio::test]
    async fn prune_drops_expired_entries() {
        let store = MemoryStore::new();
        let period = Duration::from_secs(60);
        store.increment("old", period, at(0)).await.unwrap();
        store.increment("new", period, at(90)).await.unwrap();
        assert_eq!(store.len(), 2);
        assert_eq!(store.prune(at(120)), 1);
        assert_eq!(store.len(), 1);
    }

    #[tokio::test]
    async fn concurrent_increments_are_exact() {
        let store = std::sync::Arc::new(MemoryStore::new());
        let period = Duration::from_secs(60);
        let mut handles = Vec::new();
        for _ in 0..64 {
            let store = std::sync::Arc::clone(&store);
            handles.push(tokio::spawn(async move {
                store
                    .increment("shared", period, at(0))
                    .await
                    .unwrap()
                    .count
            }));
        }
        let mut total = 0u64;
        for handle in handles {
            total = total.max(handle.await.unwrap());
        }
        // Every increment is serialized, so the last observer sees 64.
        assert_eq!(total, 64);
        assert_eq!(store.get("shared", at(0)).await.unwrap().unwrap().count, 64);
    }
}
