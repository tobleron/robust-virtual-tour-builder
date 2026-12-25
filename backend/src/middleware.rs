// @efficiency-role: service-orchestrator
use crate::api::utils::json_error_response;
use crate::metrics::ACTIVE_SESSIONS;

use crate::services::shutdown::ShutdownManager;
use crate::services::upload_quota::UploadQuotaManager;
use actix_web::{
    Error, HttpMessage,
    body::{BoxBody, EitherBody},
    dev::{Service, ServiceRequest, ServiceResponse, Transform, forward_ready},
    web,
};
use futures_util::StreamExt;
use futures_util::future::LocalBoxFuture;
use std::future::{Ready, ready};
use std::rc::Rc;
use std::sync::Arc;
use std::sync::atomic::{AtomicUsize, Ordering};
use tracing::Instrument;

pub mod rate_limiter;

// ==========================================
// QuotaCheck
// ==========================================

pub struct QuotaCheck;

impl<S, B> Transform<S, ServiceRequest> for QuotaCheck
where
    S: Service<ServiceRequest, Response = ServiceResponse<B>, Error = Error> + 'static,
    S::Future: 'static,
    B: 'static,
{
    type Response = ServiceResponse<EitherBody<B, BoxBody>>;
    type Error = Error;
    type InitError = ();
    type Transform = QuotaCheckMiddleware<S>;
    type Future = Ready<Result<Self::Transform, Self::InitError>>;

    fn new_transform(&self, service: S) -> Self::Future {
        ready(Ok(QuotaCheckMiddleware {
            service: Rc::new(service),
        }))
    }
}

pub struct QuotaCheckMiddleware<S> {
    service: Rc<S>,
}

impl<S, B> Service<ServiceRequest> for QuotaCheckMiddleware<S>
where
    S: Service<ServiceRequest, Response = ServiceResponse<B>, Error = Error> + 'static,
    S::Future: 'static,
    B: 'static,
{
    type Response = ServiceResponse<EitherBody<B, BoxBody>>;
    type Error = Error;
    type Future = LocalBoxFuture<'static, Result<Self::Response, Self::Error>>;

    forward_ready!(service);

    fn call(&self, req: ServiceRequest) -> Self::Future {
        let service = self.service.clone();

        if !should_check_quota(&req) {
            return Box::pin(async move {
                service
                    .call(req)
                    .await
                    .map(|res| res.map_body(|_, b| EitherBody::Left { body: b }))
            });
        }

        let ip_raw = req
            .connection_info()
            .realip_remote_addr()
            .unwrap_or("unknown")
            .to_string();

        // Normalize: strip port if present (handles IPv4 and some header formats)
        // Note: realip_remote_addr usually provides just the IP, but we ensure consistency here.
        let ip = ip_raw.split(':').next().unwrap_or("unknown").to_string();

        let content_length = req
            .headers()
            .get("content-length")
            .and_then(|v| v.to_str().ok())
            .and_then(|v| v.parse::<usize>().ok())
            .unwrap_or(0);

        let quota_manager = req.app_data::<web::Data<UploadQuotaManager>>().cloned();

        Box::pin(async move {
            if let Some(manager) = quota_manager {
                match manager.try_register_upload(&ip, content_length).await {
                    Err(rejection) => {
                        /* A file that is too large is not a request to slow
                        down: answering 429 sent the client into a retry loop
                        that could never succeed. Size gets 413 and says so. */
                        let status = if rejection.is_too_large() {
                            actix_web::http::StatusCode::PAYLOAD_TOO_LARGE
                        } else {
                            actix_web::http::StatusCode::TOO_MANY_REQUESTS
                        };
                        let error = if rejection.is_too_large() {
                            "Payload too large"
                        } else {
                            "Quota exceeded"
                        };
                        tracing::warn!(
                            ip = %ip,
                            size = content_length,
                            status = status.as_u16(),
                            error = %rejection,
                            "Upload rejected"
                        );

                        Ok(req
                            .into_response(json_error_response(
                                status,
                                error,
                                &rejection.message(),
                                None,
                            ))
                            .map_body(|_, b| EitherBody::Right { body: b }))
                    }
                    Ok(_upload_id) => {
                        /* A body sent with chunked transfer encoding carries no
                        Content-Length, so the registration above recorded zero
                        bytes for it and the body then streamed past every size
                        limit. Count what actually arrives and stop the body at
                        the payload cap. */
                        let counted = Arc::new(AtomicUsize::new(0));
                        let limit = manager.max_payload_size();
                        let counter = Arc::clone(&counted);
                        let mut req = req;
                        let limited = req.take_payload().map(move |chunk| match chunk {
                            Ok(bytes) => {
                                let total = counter
                                    .fetch_add(bytes.len(), Ordering::Relaxed)
                                    .saturating_add(bytes.len());
                                if total > limit {
                                    Err(actix_web::error::PayloadError::Overflow)
                                } else {
                                    Ok(bytes)
                                }
                            }
                            Err(error) => Err(error),
                        });
                        req.set_payload(actix_web::dev::Payload::Stream {
                            payload: Box::pin(limited),
                        });

                        // Process request via service
                        let res_call = service.call(req).await;

                        let streamed = counted.load(Ordering::Relaxed);
                        if streamed != content_length {
                            tracing::warn!(
                                ip = %ip,
                                declared = content_length,
                                streamed,
                                "Upload body did not match its Content-Length"
                            );
                        }

                        // Unregister upload
                        manager.unregister_upload(&ip, content_length).await;

                        res_call.map(|res| res.map_body(|_, b| EitherBody::Left { body: b }))
                    }
                }
            } else {
                service
                    .call(req)
                    .await
                    .map(|res| res.map_body(|_, b| EitherBody::Left { body: b }))
            }
        })
    }
}

fn should_check_quota(req: &ServiceRequest) -> bool {
    let path = req.path();
    path.contains("/media/")
        || path.contains("/project/save")
        || path.contains("/project/import")
        || path.contains("/project/create-tour-package")
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::services::upload_quota::QuotaConfig;
    use actix_web::{App, HttpResponse, http::StatusCode, test};

    #[actix_web::test]
    async fn test_quota_check_middleware_exists() {
        let _ = QuotaCheck;
    }

    /* A body sent with chunked transfer encoding has no Content-Length, so the
    quota used to register zero bytes and the body then streamed past every
    size limit. It is now counted as it arrives and cut off at the payload cap. */
    #[actix_web::test]
    async fn body_without_content_length_is_counted_and_capped() {
        let config = QuotaConfig {
            max_payload_size: 1024,
            ..QuotaConfig::from_env()
        };
        let manager = web::Data::new(UploadQuotaManager::new(config));
        let app = test::init_service(App::new().app_data(manager).wrap(QuotaCheck).route(
            "/api/project/save",
            web::post().to(|body: web::Bytes| async move {
                HttpResponse::Ok().body(body.len().to_string())
            }),
        ))
        .await;

        let small = test::TestRequest::post()
            .uri("/api/project/save")
            .set_payload(vec![0u8; 512])
            .to_request();
        let res = test::call_service(&app, small).await;
        assert!(res.status().is_success(), "a body inside the cap must pass");

        let oversized = test::TestRequest::post()
            .uri("/api/project/save")
            .set_payload(vec![0u8; 4096])
            .to_request();
        let res = test::call_service(&app, oversized).await;
        /* Assert the failure this test is about, by name: "not success" would
        also pass on a 404 from a misrouted request or a 500 from a broken
        handler, so the middleware could be gone and the test would be green.
        The status today is 429: QuotaCheck answers every rejection - too big,
        too many concurrent, disk - with "Quota exceeded" and TOO_MANY_REQUESTS.
        A size refusal arguably deserves 413 so a client can tell "your file is
        too large" from "slow down"; that is a product decision for the backend
        owner, and this test records the behaviour that exists until it changes. */
        assert_eq!(
            res.status(),
            actix_web::http::StatusCode::TOO_MANY_REQUESTS,
            "an oversized body is refused by QuotaCheck"
        );
    }

    /* An oversized file used to answer 429 "Quota exceeded", the same answer as
    "you are going too fast", so the client retried a request that could never
    succeed. Size is a 413 the person can act on; pace stays a 429. */
    #[actix_web::test]
    async fn an_oversized_upload_answers_413_and_says_the_file_is_too_large() {
        let config = QuotaConfig {
            max_payload_size: 1024,
            ..QuotaConfig::from_env()
        };
        let manager = web::Data::new(UploadQuotaManager::new(config));
        let app = test::init_service(App::new().app_data(manager).wrap(QuotaCheck).route(
            "/api/project/save",
            web::post().to(|| async { HttpResponse::Ok().finish() }),
        ))
        .await;

        let req = test::TestRequest::post()
            .uri("/api/project/save")
            .insert_header(("content-length", "4096"))
            .to_request();
        let res = test::call_service(&app, req).await;

        assert_eq!(res.status(), StatusCode::PAYLOAD_TOO_LARGE);
        let body = test::read_body(res).await;
        let body = String::from_utf8_lossy(&body);
        assert!(
            body.contains("Use a smaller file"),
            "the message must tell the person what to do: {body}"
        );
        assert!(
            body.contains("Payload too large"),
            "the error code must name the size, not the pace: {body}"
        );
    }

    #[actix_web::test]
    async fn too_many_uploads_in_the_window_still_answers_429() {
        let config = QuotaConfig {
            max_uploads_per_window: 1,
            ..QuotaConfig::from_env()
        };
        let manager = web::Data::new(UploadQuotaManager::new(config));
        let app = test::init_service(App::new().app_data(manager).wrap(QuotaCheck).route(
            "/api/project/save",
            web::post().to(|| async { HttpResponse::Ok().finish() }),
        ))
        .await;

        let first = test::TestRequest::post()
            .uri("/api/project/save")
            .insert_header(("content-length", "512"))
            .to_request();
        let res = test::call_service(&app, first).await;
        assert_eq!(res.status(), StatusCode::OK);

        let second = test::TestRequest::post()
            .uri("/api/project/save")
            .insert_header(("content-length", "512"))
            .to_request();
        let res = test::call_service(&app, second).await;
        assert_eq!(res.status(), StatusCode::TOO_MANY_REQUESTS);
        let body = test::read_body(res).await;
        let body = String::from_utf8_lossy(&body);
        assert!(
            body.contains("rate limit"),
            "the message must say the pace is the problem: {body}"
        );
    }

    #[actix_web::test]
    async fn test_should_check_quota_paths() {
        let req = test::TestRequest::post()
            .uri("/api/media/upload")
            .to_srv_request();
        assert!(should_check_quota(&req));

        let req = test::TestRequest::post()
            .uri("/api/project/save")
            .to_srv_request();
        assert!(should_check_quota(&req));

        let req = test::TestRequest::get().uri("/health").to_srv_request();
        assert!(!should_check_quota(&req));
    }
}

// ==========================================
// RequestTracker
// ==========================================

pub struct RequestTracker;

impl<S, B> Transform<S, ServiceRequest> for RequestTracker
where
    S: Service<ServiceRequest, Response = ServiceResponse<B>, Error = Error>,
    S::Future: 'static,
    B: 'static,
{
    type Response = ServiceResponse<EitherBody<B, BoxBody>>;
    type Error = Error;
    type InitError = ();
    type Transform = RequestTrackerMiddleware<S>;
    type Future = Ready<Result<Self::Transform, Self::InitError>>;

    fn new_transform(&self, service: S) -> Self::Future {
        ready(Ok(RequestTrackerMiddleware { service }))
    }
}

pub struct RequestTrackerMiddleware<S> {
    service: S,
}

impl<S, B> Service<ServiceRequest> for RequestTrackerMiddleware<S>
where
    S: Service<ServiceRequest, Response = ServiceResponse<B>, Error = Error>,
    S::Future: 'static,
    B: 'static,
{
    type Response = ServiceResponse<EitherBody<B, BoxBody>>;
    type Error = Error;
    type Future = LocalBoxFuture<'static, Result<Self::Response, Self::Error>>;

    forward_ready!(service);

    fn call(&self, req: ServiceRequest) -> Self::Future {
        let shutdown_manager = req.app_data::<web::Data<ShutdownManager>>().cloned();

        let request_id = req
            .headers()
            .get("X-Request-ID")
            .and_then(|v| v.to_str().ok())
            .map(|s| s.to_string())
            .unwrap_or_else(|| uuid::Uuid::new_v4().to_string());

        if let Some(manager) = &shutdown_manager
            && manager.is_shutting_down()
        {
            let retry_after = manager.estimated_retry_after_secs();
            return Box::pin(async move {
                Ok(req
                    .into_response(
                        actix_web::HttpResponse::ServiceUnavailable()
                            .insert_header(("Retry-After", retry_after.to_string()))
                            .json(serde_json::json!({
                                "error": "Service Unavailable",
                                "message": "Server is draining requests for shutdown.",
                                "requestId": request_id,
                                "draining": true,
                                "retryAfterSec": retry_after,
                            })),
                    )
                    .map_body(|_, b| EitherBody::Right { body: b }))
            });
        }

        let fut = self.service.call(req);

        let span = tracing::info_span!("request", request_id = %request_id);

        Box::pin(
            async move {
                if let Some(m) = &*ACTIVE_SESSIONS {
                    m.inc();
                }
                if let Some(manager) = shutdown_manager {
                    manager.register_request();
                    let res = fut.await;
                    manager.unregister_request();
                    if let Some(m) = &*ACTIVE_SESSIONS {
                        m.dec();
                    }
                    res.map(|res| res.map_body(|_, b| EitherBody::Left { body: b }))
                } else {
                    let res = fut.await;
                    if let Some(m) = &*ACTIVE_SESSIONS {
                        m.dec();
                    }
                    res.map(|res| res.map_body(|_, b| EitherBody::Left { body: b }))
                }
            }
            .instrument(span),
        )
    }
}

#[cfg(test)]
mod request_tracker_tests {
    use super::*;
    use crate::services::shutdown::ShutdownManager;
    use actix_web::{App, HttpResponse, http::StatusCode, test, web};
    use std::time::Duration;

    #[actix_web::test]
    async fn test_request_tracker_middleware() {
        let app = test::init_service(
            App::new()
                .wrap(RequestTracker)
                .route("/", web::get().to(HttpResponse::Ok)),
        )
        .await;

        let req = test::TestRequest::get().uri("/").to_request();
        let resp = test::call_service(&app, req).await;

        assert!(resp.status().is_success());
    }

    #[actix_web::test]
    async fn test_request_tracker_rejects_when_shutdown_started() {
        let shutdown = web::Data::new(ShutdownManager::new(Duration::from_secs(1)));
        shutdown.begin_shutdown();

        let app = test::init_service(
            App::new()
                .app_data(shutdown)
                .wrap(RequestTracker)
                .route("/", web::get().to(HttpResponse::Ok)),
        )
        .await;

        let req = test::TestRequest::get().uri("/").to_request();
        let resp = test::call_service(&app, req).await;

        assert_eq!(resp.status(), StatusCode::SERVICE_UNAVAILABLE);
    }

    #[actix_web::test]
    async fn test_request_tracker_drains_on_error_response() {
        let shutdown = web::Data::new(ShutdownManager::new(Duration::from_secs(1)));
        let shutdown_ref = shutdown.clone();

        let app = test::init_service(App::new().app_data(shutdown).wrap(RequestTracker).route(
            "/",
            web::get().to(|| async { HttpResponse::InternalServerError().finish() }),
        ))
        .await;

        let req = test::TestRequest::get().uri("/").to_request();
        let resp = test::call_service(&app, req).await;

        assert_eq!(resp.status(), StatusCode::INTERNAL_SERVER_ERROR);
        assert_eq!(shutdown_ref.active_count(), 0);
    }
}
