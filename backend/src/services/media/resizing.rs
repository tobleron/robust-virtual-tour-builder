// @efficiency: infra-adapter
/* backend/src/services/media/resizing.rs */

use fast_image_resize::{
    FilterType, PixelType, ResizeAlg, ResizeOptions, Resizer, images::Image as FrImage,
};

pub fn resize_fast_rgba(
    src_rgba: &[u8],
    src_w: u32,
    src_h: u32,
    target_width: u32,
    target_height: u32,
) -> Result<Vec<u8>, String> {
    if target_width == 0 || target_height == 0 {
        return Err("Invalid dimensions".to_string());
    }

    let src_image = FrImage::from_vec_u8(src_w, src_h, src_rgba.to_vec(), PixelType::U8x4)
        .map_err(|e| format!("FastResize Init Error: {:?}", e))?;

    let mut dst_image = FrImage::new(target_width, target_height, PixelType::U8x4);
    let mut resizer = Resizer::new();

    let options = ResizeOptions {
        algorithm: ResizeAlg::Convolution(FilterType::Lanczos3),
        ..Default::default()
    };

    resizer
        .resize(&src_image, &mut dst_image, &options)
        .map_err(|e| format!("FastResize Error: {:?}", e))?;

    Ok(dst_image.into_vec())
}

pub fn resize_fast_rgba_progressive(
    src_rgba: &[u8],
    src_w: u32,
    src_h: u32,
    target_width: u32,
    target_height: u32,
) -> Result<Vec<u8>, String> {
    // Progressive path only for very large images to reduce peak working-set churn.
    let mut cur_w = src_w;
    let mut cur_h = src_h;
    let mut cur = src_rgba.to_vec();

    while cur_w > target_width.saturating_mul(2) || cur_h > target_height.saturating_mul(2) {
        let next_w = (cur_w / 2).max(target_width);
        let next_h = (cur_h / 2).max(target_height);
        cur = resize_fast_rgba(&cur, cur_w, cur_h, next_w, next_h)?;
        cur_w = next_w;
        cur_h = next_h;
    }

    if cur_w != target_width || cur_h != target_height {
        resize_fast_rgba(&cur, cur_w, cur_h, target_width, target_height)
    } else {
        Ok(cur)
    }
}

pub fn resize_fast(
    img: &image::DynamicImage,
    target_width: u32,
    target_height: u32,
) -> Result<image::DynamicImage, String> {
    let rgba = img.to_rgba8();
    let data = resize_fast_rgba(
        &rgba,
        img.width(),
        img.height(),
        target_width,
        target_height,
    )?;

    image::RgbaImage::from_raw(target_width, target_height, data)
        .map(image::DynamicImage::ImageRgba8)
        .ok_or_else(|| "Failed to create RgbaImage from resized data".to_string())
}

/// Fit `src_w` by `src_h` inside a `max_w` by `max_h` box without changing the
/// picture's shape. A panorama is 2:1, so forcing it into a square stretches it
/// vertically and makes the encoder work on twice the pixels it needs to.
pub fn fit_within(src_w: u32, src_h: u32, max_w: u32, max_h: u32) -> (u32, u32) {
    if src_w == 0 || src_h == 0 || max_w == 0 || max_h == 0 {
        return (max_w.max(1), max_h.max(1));
    }

    // Fit inside the box, but never enlarge: a source smaller than the box has no
    // detail to gain from it, and enlarging only makes the encoder work harder.
    let scale = f64::min(
        f64::min(max_w as f64 / src_w as f64, max_h as f64 / src_h as f64),
        1.0,
    );
    let width = ((src_w as f64) * scale).round().max(1.0) as u32;
    let height = ((src_h as f64) * scale).round().max(1.0) as u32;

    (width.min(max_w), height.min(max_h))
}

#[cfg(test)]
mod fit_tests {
    use super::fit_within;

    #[test]
    fn a_large_two_to_one_panorama_keeps_its_shape_inside_a_square_box() {
        assert_eq!(fit_within(7680, 3840, 4096, 4096), (4096, 2048));
    }

    #[test]
    fn a_tall_image_is_limited_by_the_box_height() {
        assert_eq!(fit_within(1000, 4000, 4096, 4096), (1024, 4096));
    }

    #[test]
    fn an_image_already_inside_the_box_keeps_its_own_size() {
        assert_eq!(fit_within(1920, 960, 4096, 4096), (1920, 960));
    }

    #[test]
    fn the_tiny_box_keeps_the_shape_too() {
        assert_eq!(fit_within(3840, 1920, 512, 512), (512, 256));
    }

    #[test]
    fn a_panorama_that_already_fits_is_not_enlarged() {
        assert_eq!(fit_within(3840, 1920, 4096, 4096), (3840, 1920));
    }

    #[test]
    fn a_degenerate_size_does_not_divide_by_zero() {
        assert_eq!(fit_within(0, 0, 512, 512), (512, 512));
    }
}
