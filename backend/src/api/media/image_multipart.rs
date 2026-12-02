use actix_multipart::Multipart;
use futures_util::TryStreamExt as _;

use crate::api::utils::MAX_UPLOAD_SIZE;
use crate::models::{AppError, ExifMetadata};

pub struct MultipartImageData {
    pub data: Vec<u8>,
    pub filename: Option<String>,
    pub is_optimized: bool,
    pub metadata: Option<ExifMetadata>,
}

/// Largest accepted size for the small text fields (`is_optimized`, `metadata`, unknown fields).
const MAX_FIELD_SIZE: usize = 1024 * 1024;

async fn read_limited<S, E>(
    mut stream: S,
    max_size: usize,
    initial_capacity: usize,
) -> Result<Vec<u8>, AppError>
where
    S: futures_util::Stream<Item = Result<bytes::Bytes, E>> + Unpin,
    AppError: From<E>,
{
    let mut data = Vec::with_capacity(initial_capacity.min(max_size));
    while let Some(chunk) = stream.try_next().await? {
        if data.len() + chunk.len() > max_size {
            return Err(AppError::ImageError(format!(
                "Upload exceeds limit of {}",
                if max_size >= 1024 * 1024 {
                    format!("{}MB", max_size / (1024 * 1024))
                } else {
                    format!("{}KB", max_size / 1024)
                }
            )));
        }
        data.extend_from_slice(&chunk);
    }
    Ok(data)
}

async fn read_field_content(field: &mut actix_multipart::Field) -> Result<Vec<u8>, AppError> {
    read_limited(field, MAX_FIELD_SIZE, 1024).await
}

async fn read_file_field_content(
    field: &mut actix_multipart::Field,
    max_size: usize,
) -> Result<Vec<u8>, AppError> {
    read_limited(field, max_size, 32 * 1024 * 1024).await
}

async fn process_file_field(
    field: &mut actix_multipart::Field,
    original_filename: &mut Option<String>,
) -> Result<Vec<u8>, AppError> {
    if original_filename.is_none() {
        if let Some(cd) = field.content_disposition() {
            if let Some(fname) = cd.get_filename() {
                *original_filename = Some(fname.to_string());
            }
        }
    }
    read_file_field_content(field, MAX_UPLOAD_SIZE).await
}

async fn process_optimized_field(field: &mut actix_multipart::Field) -> Result<bool, AppError> {
    let value = read_field_content(field).await?;
    if let Ok(s) = String::from_utf8(value) {
        Ok(s.to_lowercase() == "true")
    } else {
        Ok(false)
    }
}

async fn process_metadata_field(
    field: &mut actix_multipart::Field,
) -> Result<Option<ExifMetadata>, AppError> {
    let value = read_field_content(field).await?;
    if let Ok(s) = String::from_utf8(value) {
        Ok(serde_json::from_str(&s).ok())
    } else {
        Ok(None)
    }
}

pub async fn read_multipart_image(mut payload: Multipart) -> Result<MultipartImageData, AppError> {
    let mut data = Vec::new();
    let mut filename: Option<String> = None;
    let mut is_optimized = false;
    let mut metadata: Option<ExifMetadata> = None;

    while let Some(mut field) = payload.try_next().await? {
        match field.name().unwrap_or("") {
            "file" => data = process_file_field(&mut field, &mut filename).await?,
            "is_optimized" => is_optimized = process_optimized_field(&mut field).await?,
            "metadata" => metadata = process_metadata_field(&mut field).await?,
            _ => {
                let _ = read_field_content(&mut field).await?;
            }
        }
    }

    Ok(MultipartImageData {
        data,
        filename,
        is_optimized,
        metadata,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use actix_multipart::MultipartError;
    use bytes::Bytes;
    use futures_util::stream;

    fn chunks(
        sizes: &[usize],
    ) -> impl futures_util::Stream<Item = Result<Bytes, MultipartError>> + Unpin {
        stream::iter(
            sizes
                .iter()
                .map(|n| Ok(Bytes::from(vec![7u8; *n])))
                .collect::<Vec<_>>(),
        )
    }

    #[actix_web::test]
    async fn read_limited_accepts_data_within_limit() {
        let data = read_limited(chunks(&[10, 20, 30]), 60, 16).await.unwrap();
        assert_eq!(data.len(), 60);
    }

    #[actix_web::test]
    async fn read_limited_rejects_data_over_limit() {
        let result = read_limited(chunks(&[40, 40]), 60, 16).await;
        assert!(matches!(result, Err(AppError::ImageError(_))));
    }

    #[actix_web::test]
    async fn small_fields_are_capped() {
        let result = read_limited(chunks(&[MAX_FIELD_SIZE, 1]), MAX_FIELD_SIZE, 1024).await;
        assert!(result.is_err());
    }
}
