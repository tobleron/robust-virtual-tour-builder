// @efficiency: infra-adapter
/* backend/src/services/media/webp.rs */

use crate::models::MetadataResponse;
use bytes::Bytes;
use image::DynamicImage;
use img_parts::riff::{RiffChunk, RiffContent};
use img_parts::webp::WebP;
use std::io::Cursor;

pub fn encode_webp(img: &DynamicImage, quality: f32) -> Result<Vec<u8>, String> {
    let (w, h) = (img.width(), img.height());
    let rgba = img.to_rgba8();
    let encoder = webp::Encoder::from_rgba(&rgba, w, h);
    let webp = encoder.encode(quality);
    Ok(webp.to_vec())
}

/// Encode a buffer we already hold as RGBA. `encode_webp` takes a DynamicImage
/// and copies the whole picture to RGBA again, which for a 4K panorama is a
/// second full-size buffer for nothing.
pub fn encode_webp_rgba(
    rgba: &[u8],
    width: u32,
    height: u32,
    quality: f32,
) -> Result<Vec<u8>, String> {
    if width == 0 || height == 0 {
        return Err("Invalid dimensions".to_string());
    }
    let encoder = webp::Encoder::from_rgba(rgba, width, height);
    Ok(encoder.encode(quality).to_vec())
}

pub fn inject_remx_chunk(
    webp_data: Vec<u8>,
    metadata: &MetadataResponse,
) -> Result<Vec<u8>, String> {
    let mut webp = WebP::from_bytes(Bytes::from(webp_data)).map_err(|e| e.to_string())?;
    let json = serde_json::to_string(metadata).map_err(|e| e.to_string())?;

    let chunk = RiffChunk::new(*b"reMX", RiffContent::Data(Bytes::from(json)));
    webp.chunks_mut().push(chunk);

    let mut writer = Cursor::new(Vec::new());
    webp.encoder()
        .write_to(&mut writer)
        .map_err(|e: std::io::Error| e.to_string())?;
    Ok(writer.into_inner())
}
