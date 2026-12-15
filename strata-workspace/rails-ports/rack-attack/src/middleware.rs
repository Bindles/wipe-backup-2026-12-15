//! The axum middleware adapter (feature `axum`).
//!
//! [`ThrottleLayer`] turns a [`Throttle`](crate::Throttle) into a tower layer
//! you put on an axum `Router`. Every request becomes a [`RequestMeta`],
//! every rule is checked, and:
//!
//! * a whitelisted or keyless request passes through untouched;
//! * a blacklisted request is answered `403`;
//! * a throttled request is answered `429` with `Retry-After` and
//!   `X-RateLimit-*` headers;
//! * an allowed request runs and carries `X-RateLimit-Limit`,
//!   `X-RateLimit-Remaining` and `X-RateLimit-Reset` on the response;
//! * a store failure is answered `503` — the limiter fails closed.
//!
//! The peer IP comes from `ConnectInfo` (what `axum::serve` installs) or,
//! when [`ThrottleLayer::trust_forwarded`] is on, from the left-most
//! `X-Forwarded-For` entry. Only enable that behind a proxy you control.
//!
//! ```
//! use axum::routing::get;
//! use axum::Router;
//! use rack_attack::middleware::ThrottleLayer;
//! use rack_attack::{MemoryStore, Rule, Throttle};
//! use std::sync::Arc;
//! use std::time::Duration;
//!
//! async fn index() -> &'static str {
//!     "ok"
//! }
//!
//! let throttle = Throttle::new(Arc::new(MemoryStore::new()))
//!     .rule(Rule::new("requests/ip", 100, Duration::from_secs(300)));
//!
//! let _app = Router::new()
//!     .route("/", get(index))
//!     .layer(ThrottleLayer::new(throttle).trust_forwarded(true));
//! ```

use std::future::Future;
use std::net::{IpAddr, SocketAddr};
use std::pin::Pin;
use std::sync::Arc;
use std::task::{Context, Poll};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use axum::body::Body;
use axum::extract::connect_info::ConnectInfo;
use axum::http::{HeaderMap, HeaderValue, Request, StatusCode};
use axum::response::{IntoResponse, Response};
use tower::{Layer, Service};

use crate::{Decision, RequestMeta, Throttle};

/// Builds the response for a rejected request (`Denied` or `Throttled`).
///
/// Set one with [`ThrottleLayer::with_responder`] to replace the built-in
/// `403` / `429` bodies — the rack-attack `throttled_responder` hook.
pub type ThrottleResponder = dyn Fn(&RequestMeta, &Decision) -> Response + Send + Sync;

/// Extracts the parts of a request the rules can key on.
///
/// The peer IP comes from `ConnectInfo` when present; otherwise, when
/// `trust_forwarded` is set, from the left-most `X-Forwarded-For` entry.
/// Headers are copied with lower-cased names so rule key functions can read
/// them portably.
pub fn request_meta<B>(req: &Request<B>, trust_forwarded: bool) -> RequestMeta {
    let mut meta = RequestMeta::new();
    if let Some(info) = req.extensions().get::<ConnectInfo<SocketAddr>>() {
        meta.ip = Some(info.ip());
    }
    if meta.ip.is_none() && trust_forwarded {
        if let Some(value) = req
            .headers()
            .get("x-forwarded-for")
            .and_then(|value| value.to_str().ok())
        {
            if let Some(first) = value.split(',').next() {
                if let Ok(ip) = first.trim().parse::<IpAddr>() {
                    meta.ip = Some(ip);
                }
            }
        }
    }
    for (name, value) in req.headers().iter() {
        if let Ok(text) = value.to_str() {
            meta.headers
                .push((name.as_str().to_ascii_lowercase(), text.to_owned()));
        }
    }
    meta
}

/// A tower layer that enforces a [`Throttle`] on every routed request.
#[derive(Clone)]
pub struct ThrottleLayer {
    throttle: Arc<Throttle>,
    trust_forwarded: bool,
    responder: Option<Arc<ThrottleResponder>>,
}

impl ThrottleLayer {
    /// A layer over `throttle`.
    pub fn new(throttle: Throttle) -> Self {
        Self {
            throttle: Arc::new(throttle),
            trust_forwarded: false,
            responder: None,
        }
    }

    /// Read the client IP from `X-Forwarded-For` when `ConnectInfo` is absent.
    ///
    /// Only enable this behind a proxy you control; otherwise clients can
    /// forge the header and dodge per-IP limits.
    pub fn trust_forwarded(mut self, trusted: bool) -> Self {
        self.trust_forwarded = trusted;
        self
    }

    /// Replace the built-in rejection bodies.
    ///
    /// The responder sees every rejected request (blacklist and throttle);
    /// allowed and exempt responses are untouched.
    pub fn with_responder<F, R>(mut self, responder: F) -> Self
    where
        F: Fn(&RequestMeta, &Decision) -> R + Send + Sync + 'static,
        R: IntoResponse,
    {
        self.responder = Some(Arc::new(move |meta, decision| {
            responder(meta, decision).into_response()
        }));
        self
    }
}

impl<S> Layer<S> for ThrottleLayer {
    type Service = ThrottleService<S>;

    fn layer(&self, inner: S) -> Self::Service {
        ThrottleService {
            inner,
            throttle: Arc::clone(&self.throttle),
            trust_forwarded: self.trust_forwarded,
            responder: self.responder.clone(),
        }
    }
}

/// The service [`ThrottleLayer`] produces; usually reached through the layer.
#[derive(Clone)]
pub struct ThrottleService<S> {
    inner: S,
    throttle: Arc<Throttle>,
    trust_forwarded: bool,
    responder: Option<Arc<ThrottleResponder>>,
}

impl<S, B> Service<Request<B>> for ThrottleService<S>
where
    S: Service<Request<B>, Response = Response> + Clone + Send + Sync + 'static,
    S::Future: Send,
    B: Send + 'static,
{
    type Response = Response;
    type Error = S::Error;
    type Future = Pin<Box<dyn Future<Output = Result<Response, S::Error>> + Send>>;

    fn poll_ready(&mut self, cx: &mut Context<'_>) -> Poll<Result<(), Self::Error>> {
        self.inner.poll_ready(cx)
    }

    fn call(&mut self, req: Request<B>) -> Self::Future {
        let meta = request_meta(&req, self.trust_forwarded);
        let throttle = Arc::clone(&self.throttle);
        let responder = self.responder.clone();
        let mut inner = self.inner.clone();

        Box::pin(async move {
            let decision = match throttle.check(&meta).await {
                Ok(decision) => decision,
                Err(error) => {
                    // Fail closed: a broken counter store must not silently
                    // remove the protection.
                    return Ok(service_unavailable(&error.to_string()));
                }
            };
            match decision {
                Decision::Exempt => Ok(inner.call(req).await?),
                Decision::Denied => Ok(deny_response(responder.as_deref(), &meta)),
                Decision::Throttled {
                    limit,
                    retry_after,
                    reset_at,
                } => Ok(throttled_response(
                    responder.as_deref(),
                    &meta,
                    limit,
                    retry_after,
                    reset_at,
                )),
                Decision::Allowed {
                    limit,
                    remaining,
                    reset_at,
                } => {
                    let mut response = inner.call(req).await?;
                    rate_headers(response.headers_mut(), limit, remaining, reset_at);
                    Ok(response)
                }
            }
        })
    }
}

fn deny_response(responder: Option<&ThrottleResponder>, meta: &RequestMeta) -> Response {
    if let Some(responder) = responder {
        return responder(meta, &Decision::Denied);
    }
    Response::builder()
        .status(StatusCode::FORBIDDEN)
        .body(Body::from("Forbidden"))
        .expect("static response builds")
}

fn throttled_response(
    responder: Option<&ThrottleResponder>,
    meta: &RequestMeta,
    limit: u64,
    retry_after: Duration,
    reset_at: SystemTime,
) -> Response {
    if let Some(responder) = responder {
        return responder(
            meta,
            &Decision::Throttled {
                limit,
                retry_after,
                reset_at,
            },
        );
    }
    let mut response = Response::builder()
        .status(StatusCode::TOO_MANY_REQUESTS)
        .body(Body::from("Rate limit exceeded."))
        .expect("static response builds");
    let headers = response.headers_mut();
    headers.insert("retry-after", numeric(ceil_secs(retry_after)));
    headers.insert("x-ratelimit-limit", numeric(limit));
    headers.insert("x-ratelimit-remaining", numeric(0));
    headers.insert("x-ratelimit-reset", numeric(unix_secs(reset_at)));
    response
}

fn rate_headers(headers: &mut HeaderMap, limit: u64, remaining: u64, reset_at: SystemTime) {
    headers.insert("x-ratelimit-limit", numeric(limit));
    headers.insert("x-ratelimit-remaining", numeric(remaining));
    headers.insert("x-ratelimit-reset", numeric(unix_secs(reset_at)));
}

fn service_unavailable(detail: &str) -> Response {
    Response::builder()
        .status(StatusCode::SERVICE_UNAVAILABLE)
        .body(Body::from(format!("throttle store unavailable: {detail}")))
        .expect("static response builds")
}

fn numeric(value: u64) -> HeaderValue {
    HeaderValue::from_str(&value.to_string()).expect("numeric header value is always valid")
}

fn unix_secs(time: SystemTime) -> u64 {
    time.duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_secs())
        .unwrap_or(0)
}

fn ceil_secs(duration: Duration) -> u64 {
    duration.as_secs() + u64::from(duration.subsec_nanos() > 0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn forwarded_ip_is_read_only_when_trusted() {
        let request = Request::builder()
            .header("x-forwarded-for", "203.0.113.9, 70.41.3.18")
            .body(Body::empty())
            .expect("request builds");
        let meta = request_meta(&request, true);
        assert_eq!(meta.ip, Some("203.0.113.9".parse().unwrap()));
        // The first entry of the chain wins, not the last.
        assert!(meta
            .headers
            .iter()
            .any(|(name, _)| name == "x-forwarded-for"));
    }

    #[test]
    fn forwarded_ip_is_ignored_when_untrusted() {
        let request = Request::builder()
            .header("x-forwarded-for", "203.0.113.9")
            .body(Body::empty())
            .expect("request builds");
        let meta = request_meta(&request, false);
        assert_eq!(meta.ip, None);
    }
}
