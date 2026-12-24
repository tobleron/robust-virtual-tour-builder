// @efficiency-role: infra-adapter
use crate::auth as auth_middleware;
use crate::middleware::rate_limiter::{RateLimitResponseTransformer, RateLimiters};
use actix_governor::Governor;
use actix_web::web;

use super::{auth, utils};
#[cfg(feature = "builder-runtime")]
use super::{geocoding, media, telemetry};

#[cfg(feature = "builder-runtime")]
pub(super) fn configure_api(cfg: &mut web::ServiceConfig, limiters: &RateLimiters) {
    cfg.service(
        web::scope("/api")
            .service(
                web::scope("/admin")
                    .wrap(auth_middleware::AuthMiddleware)
                    .wrap(RateLimitResponseTransformer::new("admin"))
                    .wrap(Governor::new(&limiters.admin))
                    .route("/shutdown", web::post().to(utils::trigger_shutdown)),
            )
            .service(
                web::scope("/telemetry")
                    .wrap(RateLimitResponseTransformer::new("telemetry"))
                    .wrap(Governor::new(&limiters.telemetry))
                    .route("/log", web::post().to(telemetry::log_telemetry))
                    .route("/error", web::post().to(telemetry::log_error))
                    .route("/batch", web::post().to(telemetry::log_batch))
                    .route("/cleanup", web::post().to(telemetry::cleanup_logs)),
            )
            .service(
                web::scope("/geocoding")
                    .wrap(RateLimitResponseTransformer::new("read"))
                    .wrap(Governor::new(&limiters.read))
                    .route("/reverse", web::post().to(geocoding::reverse_geocode))
                    .route("/stats", web::get().to(geocoding::geocode_stats))
                    .route("/cache", web::delete().to(geocoding::clear_geocode_cache)),
            )
            .service(
                web::scope("/media")
                    .route(
                        "/optimize",
                        web::post()
                            .to(media::optimize_image)
                            .wrap(RateLimitResponseTransformer::new("write"))
                            .wrap(Governor::new(&limiters.write)),
                    )
                    .route(
                        "/process-full",
                        web::post()
                            .to(media::process_image_full)
                            .wrap(RateLimitResponseTransformer::new("media_heavy"))
                            .wrap(Governor::new(&limiters.media_heavy)),
                    )
                    .route(
                        "/transcode-video",
                        web::post()
                            .to(media::transcode_video)
                            .wrap(RateLimitResponseTransformer::new("write"))
                            .wrap(Governor::new(&limiters.write)),
                    )
                    .route(
                        "/similarity",
                        web::post()
                            .to(media::batch_calculate_similarity)
                            .wrap(RateLimitResponseTransformer::new("write"))
                            .wrap(Governor::new(&limiters.write)),
                    )
                    .route(
                        "/resize-batch",
                        web::post()
                            .to(media::resize_image_batch)
                            .wrap(RateLimitResponseTransformer::new("write"))
                            .wrap(Governor::new(&limiters.write)),
                    )
                    .route(
                        "/generate-teaser",
                        web::post()
                            .to(media::generate_teaser)
                            .wrap(RateLimitResponseTransformer::new("write"))
                            .wrap(Governor::new(&limiters.write)),
                    )
                    .route(
                        "/extract-metadata",
                        web::post()
                            .to(media::extract_metadata)
                            .wrap(RateLimitResponseTransformer::new("write"))
                            .wrap(Governor::new(&limiters.write)),
                    ),
            )
            .service(
                web::scope("/auth")
                    .route(
                        "/setup/status",
                        web::get()
                            .to(auth::local_setup_status)
                            .wrap(RateLimitResponseTransformer::new("read"))
                            .wrap(Governor::new(&limiters.read)),
                    )
                    .route(
                        "/setup/bootstrap",
                        web::post()
                            .to(auth::bootstrap_local_setup)
                            .wrap(RateLimitResponseTransformer::new("write"))
                            .wrap(Governor::new(&limiters.write)),
                    )
                    .route(
                        "/local-reset",
                        web::post()
                            .to(auth::reset_local_setup)
                            .wrap(RateLimitResponseTransformer::new("write"))
                            .wrap(Governor::new(&limiters.write)),
                    )
                    .route(
                        "/signup",
                        web::post()
                            .to(auth::signup)
                            .wrap(RateLimitResponseTransformer::new("write"))
                            .wrap(Governor::new(&limiters.write)),
                    )
                    .route(
                        "/verify-email",
                        web::post()
                            .to(auth::verify_email)
                            .wrap(RateLimitResponseTransformer::new("write"))
                            .wrap(Governor::new(&limiters.write)),
                    )
                    .route(
                        "/resend-verification",
                        web::post()
                            .to(auth::resend_verification_email)
                            .wrap(RateLimitResponseTransformer::new("write"))
                            .wrap(Governor::new(&limiters.write)),
                    )
                    .route(
                        "/signin",
                        web::post()
                            .to(auth::signin)
                            .wrap(RateLimitResponseTransformer::new("write"))
                            .wrap(Governor::new(&limiters.write)),
                    )
                    .route(
                        "/step-up/verify",
                        web::post()
                            .to(auth::verify_step_up_otp)
                            .wrap(RateLimitResponseTransformer::new("write"))
                            .wrap(Governor::new(&limiters.write)),
                    )
                    .route(
                        "/step-up/resend",
                        web::post()
                            .to(auth::resend_step_up_otp)
                            .wrap(RateLimitResponseTransformer::new("write"))
                            .wrap(Governor::new(&limiters.write)),
                    )
                    .route(
                        "/signout",
                        web::post()
                            .to(auth::signout)
                            .wrap(RateLimitResponseTransformer::new("write"))
                            .wrap(Governor::new(&limiters.write)),
                    )
                    .route(
                        "/forgot-password",
                        web::post()
                            .to(auth::forgot_password)
                            .wrap(RateLimitResponseTransformer::new("write"))
                            .wrap(Governor::new(&limiters.write)),
                    )
                    .route(
                        "/reset-password",
                        web::post()
                            .to(auth::reset_password)
                            .wrap(RateLimitResponseTransformer::new("write"))
                            .wrap(Governor::new(&limiters.write)),
                    )
                    .route(
                        "/me",
                        web::get()
                            .to(auth::me)
                            .wrap(auth_middleware::AuthMiddleware)
                            .wrap(RateLimitResponseTransformer::new("read"))
                            .wrap(Governor::new(&limiters.read)),
                    )
                    .route(
                        "/change-password",
                        web::post()
                            .to(auth::change_password)
                            .wrap(auth_middleware::AuthMiddleware)
                            .wrap(RateLimitResponseTransformer::new("write"))
                            .wrap(Governor::new(&limiters.write)),
                    ),
            )
            .service(
                web::scope("/auth")
                    .wrap(auth_middleware::StepUpMiddleware)
                    .route(
                        "/trusted-devices/revoke-all",
                        web::post()
                            .to(auth::revoke_all_trusted_devices)
                            .wrap(RateLimitResponseTransformer::new("write"))
                            .wrap(Governor::new(&limiters.write)),
                    ),
            )
            .service(
                web::scope("/project")
                    .wrap(auth_middleware::AuthMiddleware)
                    .configure(|cfg| {
                        super::config_routes_project::configure_project_api(cfg, limiters)
                    }),
            )
            .route(
                "/quota/stats",
                web::get()
                    .to(super::utils::quota_stats)
                    .wrap(RateLimitResponseTransformer::new("health"))
                    .wrap(Governor::new(&limiters.health)),
            )
            .route(
                "/health",
                web::get()
                    .to(super::health::health_check)
                    .wrap(RateLimitResponseTransformer::new("health"))
                    .wrap(Governor::new(&limiters.health)),
            ),
    );
}

#[cfg(not(feature = "builder-runtime"))]
pub(super) fn configure_api(_cfg: &mut web::ServiceConfig, _limiters: &RateLimiters) {}
