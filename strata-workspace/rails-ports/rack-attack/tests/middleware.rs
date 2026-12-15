#![cfg(feature = "axum")]

use std::sync::Arc;
use std::time::{Duration, SystemTime};

use axum::body::{to_bytes, Body};
use axum::http::{Request, StatusCode};
use axum::response::Response;
use axum::routing::get;
use axum::Router;
use rack_attack::memory::MemoryStore;
use rack_attack::middleware::ThrottleLayer;
use rack_attack::{Counter, CounterStore, Decision, Rule, StoreError, Throttle};
use tower::ServiceExt;

async fn index() -> &'static str {
    "ok"
}

fn app(throttle: Throttle) -> Router {
    Router::new()
        .route("/", get(index))
        .layer(ThrottleLayer::new(throttle).trust_forwarded(true))
}

fn request_from(ip: &str) -> Request<Body> {
    Request::builder()
        .uri("/")
        .header("x-forwarded-for", ip)
        .body(Body::empty())
        .expect("request builds")
}

fn rate_limit() -> Throttle {
    Throttle::new(Arc::new(MemoryStore::new())).rule(Rule::new(
        "requests/ip",
        2,
        Duration::from_secs(60),
    ))
}

fn header(response: &Response, name: &str) -> Option<String> {
    response
        .headers()
        .get(name)
        .and_then(|value| value.to_str().ok())
        .map(|value| value.to_owned())
}

async fn body_text(response: Response) -> String {
    let bytes = to_bytes(response.into_body(), 1024)
        .await
        .expect("body reads");
    String::from_utf8_lossy(&bytes).into_owned()
}

#[tokio::test]
async fn allowed_requests_carry_rate_headers() {
    let app = app(rate_limit());
    let response = app
        .oneshot(request_from("203.0.113.7"))
        .await
        .expect("response");
    assert_eq!(response.status(), StatusCode::OK);
    assert_eq!(header(&response, "x-ratelimit-limit").as_deref(), Some("2"));
    assert_eq!(
        header(&response, "x-ratelimit-remaining").as_deref(),
        Some("1")
    );
    assert!(header(&response, "x-ratelimit-reset").is_some());
}

#[tokio::test]
async fn exceeding_the_limit_returns_429() {
    let app = app(rate_limit());
    app.clone()
        .oneshot(request_from("203.0.113.7"))
        .await
        .expect("response");
    app.clone()
        .oneshot(request_from("203.0.113.7"))
        .await
        .expect("response");
    let response = app
        .oneshot(request_from("203.0.113.7"))
        .await
        .expect("response");
    assert_eq!(response.status(), StatusCode::TOO_MANY_REQUESTS);
    assert!(header(&response, "retry-after").is_some());
    assert_eq!(
        header(&response, "x-ratelimit-remaining").as_deref(),
        Some("0")
    );
    assert_eq!(body_text(response).await, "Rate limit exceeded.");
}

#[tokio::test]
async fn limits_are_tracked_per_ip() {
    let app = app(rate_limit());
    for _ in 0..2 {
        app.clone()
            .oneshot(request_from("203.0.113.7"))
            .await
            .expect("response");
    }
    // A different client still has its full budget.
    let response = app
        .oneshot(request_from("198.51.100.4"))
        .await
        .expect("response");
    assert_eq!(response.status(), StatusCode::OK);
}

#[tokio::test]
async fn blacklisted_ips_are_denied() {
    let throttle = Throttle::new(Arc::new(MemoryStore::new()))
        .rule(Rule::new("requests/ip", 2, Duration::from_secs(60)))
        .blacklist("198.51.100.");
    let app = app(throttle);
    let response = app
        .oneshot(request_from("198.51.100.9"))
        .await
        .expect("response");
    assert_eq!(response.status(), StatusCode::FORBIDDEN);
}

#[tokio::test]
async fn whitelisted_ips_skip_every_rule() {
    let throttle = Throttle::new(Arc::new(MemoryStore::new()))
        .rule(Rule::new("requests/ip", 2, Duration::from_secs(60)))
        .whitelist("8.8.8.");
    let app = app(throttle);
    let response = app
        .oneshot(request_from("8.8.8.8"))
        .await
        .expect("response");
    assert_eq!(response.status(), StatusCode::OK);
    assert!(header(&response, "x-ratelimit-limit").is_none());
}

#[tokio::test]
async fn custom_responder_replaces_the_rejection() {
    let throttle = rate_limit();
    let app = Router::new().route("/", get(index)).layer(
        ThrottleLayer::new(throttle)
            .trust_forwarded(true)
            .with_responder(|_meta, decision| match decision {
                Decision::Throttled { .. } => (StatusCode::TOO_MANY_REQUESTS, "slow down"),
                _ => (StatusCode::FORBIDDEN, "no"),
            }),
    );
    for _ in 0..2 {
        app.clone()
            .oneshot(request_from("203.0.113.7"))
            .await
            .expect("response");
    }
    let response = app
        .oneshot(request_from("203.0.113.7"))
        .await
        .expect("response");
    assert_eq!(response.status(), StatusCode::TOO_MANY_REQUESTS);
    assert_eq!(body_text(response).await, "slow down");
}

struct Down;

#[async_trait::async_trait]
impl CounterStore for Down {
    async fn increment(
        &self,
        _key: &str,
        _period: Duration,
        _now: SystemTime,
    ) -> Result<Counter, StoreError> {
        Err(StoreError::Backend("store is down".to_owned()))
    }

    async fn get(&self, _key: &str, _now: SystemTime) -> Result<Option<Counter>, StoreError> {
        Err(StoreError::Backend("store is down".to_owned()))
    }

    async fn reset(&self, _key: &str) -> Result<(), StoreError> {
        Err(StoreError::Backend("store is down".to_owned()))
    }
}

#[tokio::test]
async fn store_failure_fails_closed() {
    let app = app(Throttle::new(Arc::new(Down)).rule(Rule::new(
        "requests/ip",
        2,
        Duration::from_secs(60),
    )));
    let response = app
        .oneshot(request_from("203.0.113.7"))
        .await
        .expect("response");
    assert_eq!(response.status(), StatusCode::SERVICE_UNAVAILABLE);
}
