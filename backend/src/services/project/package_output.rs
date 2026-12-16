// @efficiency-role: service-orchestrator
use std::collections::HashMap;

use minify_html::{Cfg, minify};
use zip::ZipWriter;
use zip::write::SimpleFileOptions;

use super::TARGETS;
use super::package_assets::{PreparedPackageAssets, SelectedProfiles};
use super::package_utils::{inline_viewer_libs, license_notice_html};

fn export_html_minifier_cfg() -> Cfg {
    Cfg {
        allow_noncompliant_unquoted_attribute_values: false,
        allow_optimal_entities: false,
        allow_removing_spaces_between_attributes: false,
        keep_closing_tags: true,
        keep_comments: false,
        keep_html_and_head_opening_tags: true,
        keep_input_type_text_attr: false,
        keep_ssi_comments: false,
        minify_css: true,
        minify_doctype: true,
        minify_js: true,
        preserve_brace_template_syntax: false,
        preserve_chevron_percent_template_syntax: false,
        remove_bangs: false,
        remove_processing_instructions: false,
    }
}

fn minify_export_html(html: &str) -> Vec<u8> {
    minify(html.as_bytes(), &export_html_minifier_cfg())
}

/// Builds one standalone (single-file) tour page: scene images and logo become
/// data URIs, the viewer library is inlined, and the third-party licence notice
/// is carried into the packaged file.
fn finalize_blob_html(
    template: &str,
    assets: &[(String, Vec<u8>)],
    logo_asset: Option<&(String, Vec<u8>)>,
    lib_assets: &std::collections::HashMap<String, Vec<u8>>,
) -> Vec<u8> {
    let blob_html = super::build_desktop_blob_html(template, assets, logo_asset);
    let inlined = inline_viewer_libs(&blob_html, lib_assets);
    let minified = minify_export_html(&inlined);
    let notice = license_notice_html();
    let text = String::from_utf8_lossy(&minified).to_string();
    text.replacen("<html", &format!("{}{}", notice, "<html"), 1)
        .into_bytes()
}

pub(super) fn write_root_launcher(
    zip: &mut ZipWriter<std::fs::File>,
    options: SimpleFileOptions,
    selected_profiles: &SelectedProfiles,
) -> Result<(), String> {
    let include_web_only = selected_profiles.include_4k
        || selected_profiles.include_2k
        || selected_profiles.include_hd;
    let include_desktop = selected_profiles.include_desktop_blob_2k;
    let include_desktop_landscape_touch_hd =
        selected_profiles.include_desktop_blob_hd_landscape_touch;
    let include_desktop_landscape_touch_2k =
        selected_profiles.include_desktop_blob_2k_landscape_touch;
    let include_desktop_landscape_touch_4k =
        selected_profiles.include_desktop_blob_4k_landscape_touch;
    super::write_zip_file(
        zip,
        options,
        "index.html",
        super::create_root_index(
            include_web_only,
            include_desktop,
            include_desktop_landscape_touch_hd,
            include_desktop_landscape_touch_2k,
            include_desktop_landscape_touch_4k,
        )
        .as_bytes(),
    )
}

pub(super) fn write_shared_assets(
    zip: &mut ZipWriter<std::fs::File>,
    options: SimpleFileOptions,
    selected_profiles: &SelectedProfiles,
    package_assets: &PreparedPackageAssets,
) -> Result<(), String> {
    if let Some((name, bytes)) = &package_assets.logo_asset {
        super::write_zip_file(
            zip,
            options,
            &format!("web_only/assets/logo/{}", name),
            bytes,
        )?;
    }

    for (lib_name, bytes) in &package_assets.lib_assets {
        super::write_zip_file(zip, options, &format!("web_only/libs/{}", lib_name), bytes)?;
        if selected_profiles.include_desktop_blob_2k {
            super::write_zip_file(zip, options, &format!("desktop/libs/{}", lib_name), bytes)?;
        }
        if selected_profiles.include_desktop_blob_hd_landscape_touch {
            super::write_zip_file(
                zip,
                options,
                &format!("desktop_landscape_touch_hd/libs/{}", lib_name),
                bytes,
            )?;
        }
        if selected_profiles.include_desktop_blob_2k_landscape_touch {
            super::write_zip_file(
                zip,
                options,
                &format!("desktop_landscape_touch/libs/{}", lib_name),
                bytes,
            )?;
        }
        if selected_profiles.include_desktop_blob_4k_landscape_touch {
            super::write_zip_file(
                zip,
                options,
                &format!("desktop_landscape_touch_4k/libs/{}", lib_name),
                bytes,
            )?;
        }
    }

    Ok(())
}

pub(super) fn write_image_assets(
    zip: &mut ZipWriter<std::fs::File>,
    options: SimpleFileOptions,
    selected_profiles: &SelectedProfiles,
    artifacts_by_resolution: &HashMap<&'static str, Vec<(String, Vec<u8>)>>,
) -> Result<(), String> {
    for (resolution_key, _, _) in TARGETS {
        let should_include = match resolution_key {
            "4k" => selected_profiles.include_4k,
            "2k" => {
                selected_profiles.include_2k
                    || selected_profiles.include_desktop_blob_2k
                    || selected_profiles.include_desktop_blob_2k_landscape_touch
            }
            "hd" => {
                selected_profiles.include_hd
                    || selected_profiles.include_desktop_blob_hd_landscape_touch
            }
            _ => false,
        };
        if !should_include {
            continue;
        }

        if let Some(artifacts) = artifacts_by_resolution.get(resolution_key) {
            for (file_name, data) in artifacts {
                super::write_zip_file(
                    zip,
                    options,
                    &format!("web_only/assets/images/{}/{}", resolution_key, file_name),
                    data,
                )?;
            }
        }
    }

    Ok(())
}

pub(super) fn write_tour_htmls(
    zip: &mut ZipWriter<std::fs::File>,
    options: SimpleFileOptions,
    fields: &HashMap<String, String>,
    selected_profiles: &SelectedProfiles,
) -> Result<(), String> {
    let html_targets = [
        ("html_4k", "4k", "tour_4k"),
        ("html_2k", "2k", "tour_2k"),
        ("html_hd", "hd", "tour_hd"),
    ];
    for (field_name, resolution_key, folder) in html_targets {
        let should_include = match resolution_key {
            "4k" => selected_profiles.include_4k,
            "2k" => selected_profiles.include_2k,
            "hd" => selected_profiles.include_hd,
            _ => false,
        };
        if !should_include {
            continue;
        }

        if let Some(web_html) = fields.get(field_name) {
            let web_only_html = super::rewrite_tour_html_for_subfolder(web_html, resolution_key);
            let minified_web_only_html = minify_export_html(&web_only_html);
            super::write_zip_file(
                zip,
                options,
                &format!("web_only/{}/index.html", folder),
                &minified_web_only_html,
            )?;
        }
    }

    Ok(())
}

pub(super) fn write_supporting_files(
    zip: &mut ZipWriter<std::fs::File>,
    options: SimpleFileOptions,
    fields: &HashMap<String, String>,
    selected_profiles: &SelectedProfiles,
    package_assets: &PreparedPackageAssets,
) -> Result<(), String> {
    write_desktop_bundle(zip, options, fields, selected_profiles, package_assets)?;
    write_web_only_support(zip, options, fields, selected_profiles)?;
    write_desktop_support(zip, options, selected_profiles)
}

pub(super) fn write_project_metadata(
    zip: &mut ZipWriter<std::fs::File>,
    options: SimpleFileOptions,
    fields: &HashMap<String, String>,
) -> Result<(), String> {
    if let Some(project_data) = fields.get("project_data") {
        super::write_zip_file(
            zip,
            options,
            "project_metadata.vt.json",
            project_data.as_bytes(),
        )?;
    }
    Ok(())
}

fn write_desktop_bundle(
    zip: &mut ZipWriter<std::fs::File>,
    options: SimpleFileOptions,
    fields: &HashMap<String, String>,
    selected_profiles: &SelectedProfiles,
    package_assets: &PreparedPackageAssets,
) -> Result<(), String> {
    if !selected_profiles.include_desktop_blob_2k
        && !selected_profiles.include_desktop_blob_hd_landscape_touch
        && !selected_profiles.include_desktop_blob_2k_landscape_touch
        && !selected_profiles.include_desktop_blob_4k_landscape_touch
    {
        return Ok(());
    }

    if selected_profiles.include_desktop_blob_2k {
        let assets_2k = package_assets
            .artifacts_by_resolution
            .get("2k")
            .ok_or_else(|| "Missing 2k assets for desktop package".to_string())?;
        let desktop_template = fields
            .get("html_desktop_2k_blob")
            .or_else(|| fields.get("html_2k"))
            .ok_or_else(|| "Missing desktop 2k html template".to_string())?;
        let minified_desktop_html = finalize_blob_html(
            desktop_template,
            assets_2k,
            package_assets.logo_asset.as_ref(),
            &package_assets.lib_assets,
        );
        super::write_zip_file(zip, options, "desktop/index.html", &minified_desktop_html)?;
    }
    if selected_profiles.include_desktop_blob_hd_landscape_touch {
        let assets_hd = package_assets
            .artifacts_by_resolution
            .get("hd")
            .ok_or_else(|| "Missing hd assets for landscape touch desktop package".to_string())?;
        let landscape_touch_template = fields
            .get("html_desktop_hd_landscape_touch_blob")
            .or_else(|| fields.get("html_hd"))
            .ok_or_else(|| "Missing landscape touch desktop hd html template".to_string())?;
        let minified_landscape_touch_html = finalize_blob_html(
            landscape_touch_template,
            assets_hd,
            package_assets.logo_asset.as_ref(),
            &package_assets.lib_assets,
        );
        super::write_zip_file(
            zip,
            options,
            "desktop_landscape_touch_hd/index.html",
            &minified_landscape_touch_html,
        )?;
    }
    if selected_profiles.include_desktop_blob_2k_landscape_touch {
        let assets_2k = package_assets
            .artifacts_by_resolution
            .get("2k")
            .ok_or_else(|| "Missing 2k assets for landscape touch desktop package".to_string())?;
        let landscape_touch_template = fields
            .get("html_desktop_2k_landscape_touch_blob")
            .or_else(|| fields.get("html_desktop_2k_blob"))
            .or_else(|| fields.get("html_2k"))
            .ok_or_else(|| "Missing landscape touch desktop 2k html template".to_string())?;
        let minified_landscape_touch_html = finalize_blob_html(
            landscape_touch_template,
            assets_2k,
            package_assets.logo_asset.as_ref(),
            &package_assets.lib_assets,
        );
        super::write_zip_file(
            zip,
            options,
            "desktop_landscape_touch/index.html",
            &minified_landscape_touch_html,
        )?;
    }
    if selected_profiles.include_desktop_blob_4k_landscape_touch {
        let assets_4k = package_assets
            .artifacts_by_resolution
            .get("4k")
            .ok_or_else(|| "Missing 4k assets for landscape touch desktop package".to_string())?;
        let landscape_touch_template = fields
            .get("html_desktop_4k_landscape_touch_blob")
            .or_else(|| fields.get("html_4k"))
            .ok_or_else(|| "Missing landscape touch desktop 4k html template".to_string())?;
        let minified_landscape_touch_html = finalize_blob_html(
            landscape_touch_template,
            assets_4k,
            package_assets.logo_asset.as_ref(),
            &package_assets.lib_assets,
        );
        super::write_zip_file(
            zip,
            options,
            "desktop_landscape_touch_4k/index.html",
            &minified_landscape_touch_html,
        )?;
    }
    Ok(())
}

fn write_web_only_support(
    zip: &mut ZipWriter<std::fs::File>,
    options: SimpleFileOptions,
    fields: &HashMap<String, String>,
    selected_profiles: &SelectedProfiles,
) -> Result<(), String> {
    if selected_profiles.include_4k || selected_profiles.include_2k || selected_profiles.include_hd
    {
        if let Some(index_html) = fields.get("html_index") {
            let web_only_index = super::rewrite_web_only_index_html(index_html);
            let minified_web_only_index = minify_export_html(&web_only_index);
            super::write_zip_file(
                zip,
                options,
                "web_only/index.html",
                &minified_web_only_index,
            )?;
        }

        super::write_zip_file(
            zip,
            options,
            "web_only/DEPLOYMENT_README.txt",
            super::create_web_only_deployment_readme().as_bytes(),
        )?;

        if let Some(embed_codes) = fields.get("embed_codes") {
            super::write_zip_file(
                zip,
                options,
                "web_only/embed_codes.txt",
                embed_codes.as_bytes(),
            )?;
        }
    }

    Ok(())
}

fn write_desktop_support(
    zip: &mut ZipWriter<std::fs::File>,
    options: SimpleFileOptions,
    selected_profiles: &SelectedProfiles,
) -> Result<(), String> {
    if selected_profiles.include_desktop_blob_2k {
        super::write_zip_file(
            zip,
            options,
            "desktop/README.txt",
            super::create_desktop_readme().as_bytes(),
        )?;
        super::write_zip_file(
            zip,
            options,
            "desktop/embed_codes.txt",
            b"DESKTOP PACKAGE\n\nOpen:\ndesktop/index.html\n",
        )?;
    }

    if selected_profiles.include_desktop_blob_2k_landscape_touch {
        super::write_zip_file(
            zip,
            options,
            "desktop_landscape_touch/README.txt",
            super::create_desktop_landscape_touch_readme("desktop_landscape_touch", "2K")
                .as_bytes(),
        )?;
        super::write_zip_file(
            zip,
            options,
            "desktop_landscape_touch/embed_codes.txt",
            b"LANDSCAPE TOUCH PACKAGE\n\nOpen:\ndesktop_landscape_touch/index.html\n",
        )?;
    }

    if selected_profiles.include_desktop_blob_hd_landscape_touch {
        super::write_zip_file(
            zip,
            options,
            "desktop_landscape_touch_hd/README.txt",
            super::create_desktop_landscape_touch_readme("desktop_landscape_touch_hd", "HD")
                .as_bytes(),
        )?;
        super::write_zip_file(
            zip,
            options,
            "desktop_landscape_touch_hd/embed_codes.txt",
            b"LANDSCAPE TOUCH HD PACKAGE\n\nOpen:\ndesktop_landscape_touch_hd/index.html\n",
        )?;
    }

    if selected_profiles.include_desktop_blob_4k_landscape_touch {
        super::write_zip_file(
            zip,
            options,
            "desktop_landscape_touch_4k/README.txt",
            super::create_desktop_landscape_touch_readme("desktop_landscape_touch_4k", "4K")
                .as_bytes(),
        )?;
        super::write_zip_file(
            zip,
            options,
            "desktop_landscape_touch_4k/embed_codes.txt",
            b"LANDSCAPE TOUCH 4K PACKAGE\n\nOpen:\ndesktop_landscape_touch_4k/index.html\n",
        )?;
    }

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::minify_export_html;

    #[test]
    fn minify_export_html_reduces_markup_and_keeps_inline_runtime() {
        let html = r#"<!DOCTYPE html>
        <html>
          <head>
            <style>
              body {
                color: red;
              }
            </style>
          </head>
          <body>
            <script>
              const value = 1 + 2;
              window.__test = value;
            </script>
            <div class="hero"> Hello Tour </div>
          </body>
        </html>"#;

        let minified = minify_export_html(html);
        let minified_str = String::from_utf8(minified).expect("minified html should remain utf-8");

        assert!(minified_str.len() < html.len());
        assert!(minified_str.contains("<script>"));
        assert!(minified_str.contains("window.__test"));
        assert!(minified_str.contains("Hello Tour"));
        assert!(!minified_str.contains("const value = 1 + 2;"));
        assert!(!minified_str.contains('\n'));
    }
}
