use super::*;

#[test]
fn teaser_output_format_parses_mp4_and_defaults_to_webm() {
    assert_eq!(
        TeaserOutputFormat::from_name("mp4"),
        TeaserOutputFormat::Mp4
    );
    assert_eq!(
        TeaserOutputFormat::from_name("MP4"),
        TeaserOutputFormat::Mp4
    );
    assert_eq!(
        TeaserOutputFormat::from_name("webm"),
        TeaserOutputFormat::Webm
    );
    assert_eq!(
        TeaserOutputFormat::from_name("unexpected-format"),
        TeaserOutputFormat::Webm
    );
}
