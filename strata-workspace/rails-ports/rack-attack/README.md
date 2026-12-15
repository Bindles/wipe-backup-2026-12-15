# rack-attack

Rails-style request throttling for Rust web services, on tokio and axum. A
port of the [rack-attack](https://github.com/kickified/rack-attack) gem,
shaped so Laravel's `ThrottleRequests` maps onto it one-to-one.

The core is framework-free: named rules, an IP blacklist and whitelist, and a
pluggable `CounterStore`. The `axum` feature adds a tower middleware.
Dependencies are memory + SQL only — no Redis, no NATS.

## Lineage (Ruby → Rust)

| rack-attack (Ruby) | rack-attack (Rust) |
|---|---|
| `Rack::Attack.throttle("requests/ip", limit: 100, period: 5.minutes) { \|req\| req.ip }` | `Rule::new("requests/ip", 100, Duration::from_secs(300))` — default key is the IP; `.key(...)` customizes |
| block returns `nil` → request not throttled | key function returns `None` |
| `Rack::Attack.blacklist("10.0.0.1")` | `Throttle::blacklist("10.0.0.1")` (prefix match, not CIDR) |
| `Rack::Attack.whitelist("10.0.0.1")` | `Throttle::whitelist("10.0.0.1")` |
| `Rack::Attack.throttled_responder = ->(req) { ... }` | `ThrottleLayer::with_responder(\|meta, decision\| ...)` |
| Redis `INCR` + `EXPIRE` | `CounterStore` trait; `MemoryStore` (built-in), `PgCounterStore` (`sql-postgres` feature) |
| middleware in the Rack chain | `ThrottleLayer` on an axum `Router` |
| `req.ip` | `RequestMeta.ip` — `ConnectInfo`, or trusted `X-Forwarded-For` |

Laravel mapping: `ThrottleRequests` is one `Rule` per route plus this
middleware; `Retry-After` and `X-RateLimit-*` headers match Laravel's.

## Quickstart (axum)

```rust
use axum::routing::get;
use axum::Router;
use rack_attack::middleware::ThrottleLayer;
use rack_attack::{MemoryStore, Rule, Throttle};
use std::sync::Arc;
use std::time::Duration;

async fn index() -> &'static str {
    "ok"
}

let throttle = Throttle::new(Arc::new(MemoryStore::new()))
    .rule(Rule::new("requests/ip", 100, Duration::from_secs(300)))
    .rule(
        Rule::new("paid/api", 1000, Duration::from_secs(60))
            .key(|meta| meta.user_id.clone()),
    );

let app = Router::new()
    .route("/", get(index))
    .layer(ThrottleLayer::new(throttle));
```

## Responses

- **Allowed** — the handler runs; the response carries `X-RateLimit-Limit`,
  `X-RateLimit-Remaining` and `X-RateLimit-Reset` (Unix seconds).
- **Throttled** — `429` with `Retry-After` and the same headers
  (`Remaining: 0`). Replace the body with `with_responder`.
- **Blacklisted** — `403`. **Whitelisted** — passes through untouched.
- **Store error** — `503`. The limiter fails closed: a broken counter store
  never silently removes the protection.

## Stores

- `MemoryStore` — one process, exact (increments are serialized), no
  dependencies. Right for tests and single-node deployments.
- `PgCounterStore` (`sql-postgres` feature) — one atomic upsert per request,
  shared across processes and restarts. Create the table once with
  `create_table()` (idempotent DDL). Timestamps are Unix millis, so no
  date/time crate is needed. v0.1 speaks plaintext Postgres — zero native
  dependencies, so it builds anywhere with no C toolchain. To connect over
  TLS, declare `sqlx` in your own `Cargo.toml` with
  `runtime-tokio-native-tls` or `runtime-tokio-rustls`; Cargo merges the
  features and the same store works unchanged.
- Any framework can implement `CounterStore` against its own adapter (SQLite
  through a framework driver, MySQL, an existing pool) — this crate never
  needs to know which.

## Framework adapters (phase 2)

- **iron**: a filter that builds `RequestMeta` from the iron request and
  applies the decision.
- **laravel-rust**: a `ThrottleRequests`-shaped middleware over the same core.

## Tests

```
cargo test                                   # core + memory store
cargo test --features axum                   # middleware + integration
cargo test --features sql-postgres -- --ignored   # needs RACK_ATTACK_POSTGRES_URL
```

## Roadmap

- Sliding-window and token-bucket algorithms (the `CounterStore` seam exists;
  v0.1 is fixed-window, matching both gems).
- CIDR blacklists and whitelists.
- Per-route rule sets for framework adapters.

## License

MIT.