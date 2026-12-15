//! # rack-attack
//!
//! Rails-style request throttling for Rust web services, on tokio and axum.
//!
//! This crate is a port of the [rack-attack](https://github.com/kickified/rack-attack)
//! gem: named throttle rules, each with a limit and a window; an IP blacklist
//! and whitelist; and a pluggable counter store. The core knows nothing about
//! HTTP — it counts keyed events against a [`CounterStore`]. The `axum`
//! feature adds a tower middleware that turns a request into a [`RequestMeta`],
//! enforces every rule, and answers a throttled request with `429` plus the
//! standard rate-limit headers. Laravel's `ThrottleRequests` middleware has
//! the same shape: per-route limits, `Retry-After` and `X-RateLimit-*` headers.
//!
//! A throttled request is rejected *before* the handler runs. When the store
//! itself errors, the limiter fails closed with `503` — a broken counter store
//! does not silently remove the protection.
//!
//! ```
//! use rack_attack::{Decision, MemoryStore, RequestMeta, Rule, Throttle};
//! use std::sync::Arc;
//! use std::time::Duration;
//!
//! let throttle = Throttle::new(Arc::new(MemoryStore::new()))
//!     .rule(Rule::new("requests/ip", 2, Duration::from_secs(60)));
//!
//! let meta = RequestMeta::new().with_ip("203.0.113.7".parse().unwrap());
//! let runtime = tokio::runtime::Runtime::new().unwrap();
//!
//! let first = runtime.block_on(throttle.check(&meta)).unwrap();
//! assert!(matches!(first, Decision::Allowed { remaining: 1, .. }));
//!
//! let second = runtime.block_on(throttle.check(&meta)).unwrap();
//! assert!(matches!(second, Decision::Allowed { remaining: 0, .. }));
//!
//! let third = runtime.block_on(throttle.check(&meta)).unwrap();
//! assert!(matches!(third, Decision::Throttled { .. }));
//! ```

use std::fmt;
use std::net::IpAddr;
use std::sync::Arc;
use std::time::{Duration, SystemTime};

pub mod memory;

#[cfg(feature = "sql-postgres")]
pub mod sql;

#[cfg(feature = "axum")]
pub mod middleware;

pub use memory::MemoryStore;

/// What the limiter knows about one request.
///
/// The core never sees an HTTP request: the framework adapter fills this in
/// (peer address, authenticated user, headers) and the rules key on it. A rule
/// whose key function returns `None` skips that request, which is how
/// rack-attack's block form works — return `nil` and the request is not
/// throttled.
#[derive(Debug, Clone, Default)]
pub struct RequestMeta {
    /// Peer IP address, when the server or a trusted proxy chain supplied one.
    pub ip: Option<IpAddr>,
    /// Authenticated user id, when the adapter knows it.
    pub user_id: Option<String>,
    /// Request headers, lower-cased names, first value per name.
    pub headers: Vec<(String, String)>,
}

impl RequestMeta {
    /// An empty meta: no IP, no user, no headers.
    pub fn new() -> Self {
        Self::default()
    }

    /// Sets the peer IP address.
    pub fn with_ip(mut self, ip: IpAddr) -> Self {
        self.ip = Some(ip);
        self
    }

    /// Sets the authenticated user id.
    pub fn with_user_id(mut self, user_id: impl Into<String>) -> Self {
        self.user_id = Some(user_id.into());
        self
    }

    /// Adds one header (name is lower-cased for consistency).
    pub fn with_header(mut self, name: impl AsRef<str>, value: impl Into<String>) -> Self {
        self.headers
            .push((name.as_ref().to_ascii_lowercase(), value.into()));
        self
    }
}

fn ip_key(meta: &RequestMeta) -> Option<String> {
    meta.ip.map(|ip| ip.to_string())
}

/// A rule's key function: computes the throttle key for a request, or
/// returns `None` to exempt the request from the rule.
pub type KeyFn = Arc<dyn Fn(&RequestMeta) -> Option<String> + Send + Sync>;

/// One named throttle: a limit within a window, keyed per request.
///
/// The counter key is the rule name plus the key the rule computes, so two
/// rules never share a counter even if they produce the same key string.
#[derive(Clone)]
pub struct Rule {
    name: String,
    limit: u64,
    period: Duration,
    key: KeyFn,
}

impl Rule {
    /// A rule named `name` that allows `limit` requests per `period`.
    ///
    /// The default key is the request IP; a request without an IP is not
    /// throttled by this rule.
    ///
    /// ```
    /// use rack_attack::{RequestMeta, Rule};
    /// use std::time::Duration;
    ///
    /// let rule = Rule::new("requests/ip", 100, Duration::from_secs(300));
    /// let meta = RequestMeta::new().with_ip("198.51.100.2".parse().unwrap());
    /// assert_eq!(rule.key_of(&meta).as_deref(), Some("198.51.100.2"));
    /// ```
    pub fn new(name: impl Into<String>, limit: u64, period: Duration) -> Self {
        Self {
            name: name.into(),
            limit,
            period,
            key: Arc::new(ip_key),
        }
    }

    /// Replaces the key function. Returning `None` exempts the request.
    ///
    /// ```
    /// use rack_attack::{RequestMeta, Rule};
    /// use std::time::Duration;
    ///
    /// let rule = Rule::new("paid/api", 1000, Duration::from_secs(60))
    ///     .key(|meta| meta.user_id.clone());
    /// let meta = RequestMeta::new().with_user_id("user-42");
    /// assert_eq!(rule.key_of(&meta).as_deref(), Some("user-42"));
    /// ```
    pub fn key<F>(mut self, key: F) -> Self
    where
        F: Fn(&RequestMeta) -> Option<String> + Send + Sync + 'static,
    {
        self.key = Arc::new(key);
        self
    }

    /// The rule name, used to namespace its counters.
    pub fn name(&self) -> &str {
        &self.name
    }

    /// The maximum number of requests allowed per window.
    pub fn limit(&self) -> u64 {
        self.limit
    }

    /// The window length.
    pub fn period(&self) -> Duration {
        self.period
    }

    /// The key this rule computes for `meta`, or `None` to exempt the request.
    pub fn key_of(&self, meta: &RequestMeta) -> Option<String> {
        (self.key)(meta)
    }
}

/// The result of one counter increment.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Counter {
    /// Requests counted in the current window, including this one.
    pub count: u64,
    /// When the current window ends and the count resets.
    pub reset_at: SystemTime,
}

/// A counter store failure. The limiter treats this as fatal for the request:
/// it fails closed rather than silently allowing everything through.
#[derive(Debug)]
pub enum StoreError {
    /// The backend reported a failure; the message is backend-specific.
    Backend(String),
}

impl fmt::Display for StoreError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            StoreError::Backend(message) => write!(f, "counter store: {message}"),
        }
    }
}

impl std::error::Error for StoreError {}

#[cfg(feature = "sql-postgres")]
impl From<sqlx::Error> for StoreError {
    fn from(error: sqlx::Error) -> Self {
        StoreError::Backend(error.to_string())
    }
}

/// Where throttle counts live.
///
/// Implementations must be safe to share across tasks. [`MemoryStore`] is the
/// built-in store; the `sql-postgres` feature adds a Postgres-backed store;
/// any framework can implement this trait against its own database adapter
/// (SQLite, MySQL, or an existing connection pool) without this crate knowing.
#[async_trait::async_trait]
pub trait CounterStore: Send + Sync {
    /// Counts one request under `key` and returns the new count and the
    /// window end. A request that arrives after the window elapsed starts a
    /// fresh window at count `1`.
    async fn increment(
        &self,
        key: &str,
        period: Duration,
        now: SystemTime,
    ) -> Result<Counter, StoreError>;

    /// The current count for `key`, if a live window exists.
    async fn get(&self, key: &str, now: SystemTime) -> Result<Option<Counter>, StoreError>;

    /// Forgets the window for `key`, so the next request starts a fresh one.
    async fn reset(&self, key: &str) -> Result<(), StoreError>;
}

/// The outcome of checking every rule against one request.
#[derive(Debug, Clone, Copy)]
pub enum Decision {
    /// Whitelisted, or no rule produced a key: pass through without headers.
    Exempt,
    /// Blacklisted: reject the request.
    Denied,
    /// Allowed, with the headers of the strictest rule that keyed.
    Allowed {
        /// The limit of the strictest rule.
        limit: u64,
        /// Requests left in the current window under that rule.
        remaining: u64,
        /// When that rule's window ends.
        reset_at: SystemTime,
    },
    /// A rule's limit was exceeded: reject with `429`.
    Throttled {
        /// The limit of the rule that rejected.
        limit: u64,
        /// How long until its window ends.
        retry_after: Duration,
        /// When that rule's window ends.
        reset_at: SystemTime,
    },
}

/// The throttle engine: rules, blacklist and whitelist over one counter store.
///
/// Whitelists are checked first, then the blacklist, then every rule. The
/// first rule that rejects decides the response; if all rules allow, the
/// headers report the strictest one (smallest remaining).
#[derive(Clone)]
pub struct Throttle {
    store: Arc<dyn CounterStore>,
    rules: Vec<Rule>,
    blacklist: Vec<String>,
    whitelist: Vec<String>,
}

impl Throttle {
    /// A throttle over `store`, with no rules yet.
    pub fn new(store: Arc<dyn CounterStore>) -> Self {
        Self {
            store,
            rules: Vec::new(),
            blacklist: Vec::new(),
            whitelist: Vec::new(),
        }
    }

    /// Adds a rule. Chainable.
    pub fn rule(mut self, rule: Rule) -> Self {
        self.rules.push(rule);
        self
    }

    /// Rejects any request whose IP starts with `ip` (a prefix, not CIDR).
    /// Chainable; call once per address or prefix.
    pub fn blacklist(mut self, ip: impl AsRef<str>) -> Self {
        self.blacklist.push(ip.as_ref().to_owned());
        self
    }

    /// Exempts any request whose IP starts with `ip` from every rule.
    /// Chainable; call once per address or prefix.
    pub fn whitelist(mut self, ip: impl AsRef<str>) -> Self {
        self.whitelist.push(ip.as_ref().to_owned());
        self
    }

    /// The counter store.
    pub fn store(&self) -> &Arc<dyn CounterStore> {
        &self.store
    }

    /// The configured rules, in order.
    pub fn rules(&self) -> &[Rule] {
        &self.rules
    }

    /// Checks `meta` against every rule, using the current time.
    pub async fn check(&self, meta: &RequestMeta) -> Result<Decision, StoreError> {
        self.check_at(meta, SystemTime::now()).await
    }

    /// Checks `meta` against every rule at a caller-chosen instant.
    ///
    /// Passing `now` explicitly is how tests pin the clock; adapters may use
    /// it to share one timestamp across rules.
    ///
    /// ```
    /// use rack_attack::{Decision, MemoryStore, RequestMeta, Rule, Throttle};
    /// use std::sync::Arc;
    /// use std::time::{Duration, SystemTime};
    ///
    /// let throttle = Throttle::new(Arc::new(MemoryStore::new()))
    ///     .rule(Rule::new("requests/ip", 1, Duration::from_secs(60)));
    /// let meta = RequestMeta::new().with_ip("192.0.2.10".parse().unwrap());
    /// let now = SystemTime::UNIX_EPOCH + Duration::from_secs(1_000);
    ///
    /// let runtime = tokio::runtime::Runtime::new().unwrap();
    /// let first = runtime.block_on(throttle.check_at(&meta, now)).unwrap();
    /// assert!(matches!(first, Decision::Allowed { remaining: 0, .. }));
    ///
    /// // The same instant is still inside the window.
    /// let again = runtime
    ///     .block_on(throttle.check_at(&meta, now + Duration::from_secs(30)))
    ///     .unwrap();
    /// assert!(matches!(again, Decision::Throttled { retry_after, .. }));
    /// assert_eq!(retry_after, Duration::from_secs(30));
    /// ```
    pub async fn check_at(
        &self,
        meta: &RequestMeta,
        now: SystemTime,
    ) -> Result<Decision, StoreError> {
        if let Some(ip) = meta.ip {
            let address = ip.to_string();
            if self
                .whitelist
                .iter()
                .any(|prefix| address.starts_with(prefix.as_str()))
            {
                return Ok(Decision::Exempt);
            }
            if self
                .blacklist
                .iter()
                .any(|prefix| address.starts_with(prefix.as_str()))
            {
                return Ok(Decision::Denied);
            }
        }

        let mut strictest: Option<(u64, u64, SystemTime)> = None;
        for rule in &self.rules {
            let Some(key) = rule.key_of(meta) else {
                continue;
            };
            let counter = self
                .store
                .increment(&format!("{}:{}", rule.name(), key), rule.period(), now)
                .await?;
            if counter.count > rule.limit() {
                let retry_after = counter
                    .reset_at
                    .duration_since(now)
                    .unwrap_or(Duration::ZERO);
                return Ok(Decision::Throttled {
                    limit: rule.limit(),
                    retry_after,
                    reset_at: counter.reset_at,
                });
            }
            let remaining = rule.limit() - counter.count;
            match strictest {
                Some((previous, _, _)) if previous <= remaining => {}
                _ => strictest = Some((remaining, rule.limit(), counter.reset_at)),
            }
        }

        match strictest {
            Some((remaining, limit, reset_at)) => Ok(Decision::Allowed {
                limit,
                remaining,
                reset_at,
            }),
            None => Ok(Decision::Exempt),
        }
    }
}

/// Adds `duration` to a time, saturating instead of panicking on overflow.
pub(crate) fn advance(time: SystemTime, duration: Duration) -> SystemTime {
    time.checked_add(duration).unwrap_or(time)
}
