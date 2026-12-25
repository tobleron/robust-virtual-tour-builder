use actix_multipart::Multipart;
use actix_web::{HttpMessage, HttpRequest, HttpResponse, web};
use bytes::Bytes;
use std::path::PathBuf;
use tokio::io::AsyncReadExt as _;

use crate::api::project_multipart;
use crate::api::utils::get_temp_path;
use crate::models::{AppError, User};
use crate::services::project;

use super::CleanupGuard;

/// Removes a temporary export file when the response that streams it is gone,
/// whether it was sent in full or the client disconnected halfway through.
struct DeleteOnDrop(Option<PathBuf>);

impl Drop for DeleteOnDrop {
    fn drop(&mut self) {
        if let Some(path) = self.0.take()
            && let Err(error) = std::fs::remove_file(&path)
        {
            tracing::warn!(
                path = %path.display(),
                error = %error,
                "EXPORT_TEMP_CLEANUP_FAILED"
            );
        }
    }
}

/// Streams a finished export from disk instead of reading it into memory.
///
/// A tour exported at 4K, 2K and HD is a package of hundreds of megabytes, so
/// handing it back as one `Vec` made every export an allocation the size of the
/// package, and two exports at once were an out-of-memory the user reads as
/// "export failed" with no reason.
pub(super) async fn stream_export_file(path: PathBuf) -> Result<HttpResponse, AppError> {
    let cleanup = DeleteOnDrop(Some(path.clone()));
    let length = tokio::fs::metadata(&path)
        .await
        .map_err(AppError::IoError)?
        .len();
    let file = tokio::fs::File::open(&path)
        .await
        .map_err(AppError::IoError)?;

    let stream = futures_util::stream::unfold(
        (file, cleanup, false),
        |(mut file, cleanup, finished)| async move {
            if finished {
                return None;
            }
            let mut buffer = vec![0u8; 64 * 1024];
            match file.read(&mut buffer).await {
                Ok(0) => None,
                Ok(read) => {
                    buffer.truncate(read);
                    Some((
                        Ok::<Bytes, std::io::Error>(Bytes::from(buffer)),
                        (file, cleanup, false),
                    ))
                }
                Err(error) => Some((Err(error), (file, cleanup, true))),
            }
        },
    );

    Ok(HttpResponse::Ok()
        .content_type("application/zip")
        .insert_header(("Content-Length", length.to_string()))
        .streaming(stream))
}

#[cfg(test)]
mod streaming_export_tests {
    use super::*;
    use actix_web::body::to_bytes;

    #[actix_web::test]
    async fn the_finished_export_is_streamed_and_then_deleted() {
        let temp = tempfile::tempdir().expect("temp dir");
        let path = temp.path().join("tour.zip");
        std::fs::write(&path, b"a tour package").expect("write the package");

        let response = stream_export_file(path.clone())
            .await
            .expect("the export must stream");
        assert!(path.exists(), "the file must live while it is being sent");

        let body = to_bytes(response.into_body())
            .await
            .expect("the body must read");
        assert_eq!(&body[..], b"a tour package");
        assert!(
            !path.exists(),
            "the temporary export must be deleted once it has been sent"
        );
    }

    #[actix_web::test]
    async fn an_abandoned_export_is_deleted_too() {
        let temp = tempfile::tempdir().expect("temp dir");
        let path = temp.path().join("tour.zip");
        std::fs::write(&path, b"a tour package").expect("write the package");

        let response = stream_export_file(path.clone())
            .await
            .expect("the export must stream");
        drop(response);

        assert!(
            !path.exists(),
            "a client that disconnects must not leave the package on disk"
        );
    }
}

#[tracing::instrument(skip(payload, req), name = "create_tour_package")]
pub(super) async fn create_tour_package(
    req: HttpRequest,
    payload: Multipart,
) -> Result<HttpResponse, AppError> {
    let user = req
        .extensions()
        .get::<User>()
        .cloned()
        .ok_or(AppError::Unauthorized("Authentication required".into()))?;

    tracing::info!(module = "Exporter", user_id = %user.id, "CREATE_PACKAGE_START");

    let zip_path = get_temp_path("zip");
    let zip_path_clone = zip_path.clone();

    let timeout_duration = std::time::Duration::from_secs(600);

    let result: Result<Result<(), AppError>, tokio::time::error::Elapsed> =
        tokio::time::timeout(timeout_duration, async {
            let (image_files, fields) =
                project_multipart::parse_tour_package_multipart(payload).await?;
            let mut guard = CleanupGuard(Some(image_files));

            web::block(move || {
                let files = guard.0.take().unwrap_or_default();
                project::create_tour_package(files, fields, zip_path_clone)
            })
            .await
            .map_err(|error| AppError::InternalError(error.to_string()))?
            .map_err(|error| {
                // A tour the person can fix is their error, not a server fault:
                // it has to reach them as a 4xx carrying the sentence that says
                // what is missing, not as "the server hit an error".
                if error.is_content() {
                    AppError::ValidationError(error.message().to_string())
                } else {
                    AppError::InternalError(error.message().to_string())
                }
            })
        })
        .await;

    match result {
        Ok(Ok(())) => {
            tracing::info!(module = "Exporter", user_id = %user.id, "CREATE_PACKAGE_COMPLETE");
            stream_export_file(zip_path).await
        }
        Ok(Err(error)) => {
            let _ = tokio::fs::remove_file(&zip_path).await;
            tracing::error!(module = "Exporter", user_id = %user.id, error = ?error, "CREATE_PACKAGE_FAILED");
            Err(error)
        }
        Err(_) => {
            let _ = tokio::fs::remove_file(&zip_path).await;
            tracing::error!(module = "Exporter", user_id = %user.id, "CREATE_PACKAGE_TIMEOUT");
            Err(AppError::InternalError(
                "Export timed out after 10 minutes".into(),
            ))
        }
    }
}
