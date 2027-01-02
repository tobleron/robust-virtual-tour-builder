/* The builder and every exported tour used to ask Google for Outfit. A build
   that reintroduced the link would still look right on a machine with a network
   and quietly fall back on one without, so the sources are checked here and the
   built dist and a real exported package are checked by
   scripts/check-no-third-party-fonts.mjs and
   tests/e2e/no-third-party-fonts.spec.ts. */
import { describe, it, expect } from 'vitest';
import fs from 'fs';
import path from 'path';
import * as EmbeddedTourFonts from '../../src/systems/TourTemplates/EmbeddedTourFonts.bs.js';

const root = process.cwd();
const read = (relative) => fs.readFileSync(path.join(root, relative), 'utf8');
const FONT_HOSTS = ['fonts.googleapis.com', 'fonts.gstatic.com'];

const filesThatRenderHtml = [
  'index.html',
  'src/systems/TourTemplates/TourAssets.res',
  'src/systems/TourTemplates/TourStyles.res',
  'src/systems/TourTemplateHtmlSupportRender.res',
  'src/systems/Exporter/ExporterPackagingTemplates.res',
  'src/systems/Exporter/ExporterPackagingWebIndex.res',
];

describe('fonts come with the app, not from a third party', () => {
  it('names no font CDN in the pages and templates that ship', () => {
    const offenders = filesThatRenderHtml.filter((file) => {
      const text = read(file);
      return FONT_HOSTS.some((host) => text.includes(host));
    });
    expect(offenders).toEqual([]);
  });

  it('lets the page load its own font and nothing from a font CDN', () => {
    const html = read('index.html');
    const csp = html.match(/http-equiv="Content-Security-Policy"\s+content="([^"]+)"/);
    expect(csp).not.toBeNull();
    const policy = csp[1];
    expect(policy).toContain("font-src 'self'");
    expect(policy).not.toContain('fonts.gstatic.com');
    expect(policy).not.toContain('fonts.googleapis.com');
    expect(html).not.toContain('preconnect');
  });

  it('serves Outfit from the app and ships both font files', () => {
    const css = read('css/fonts.css');
    expect(css.match(/@font-face/g)).toHaveLength(2);
    expect(css).toContain("url('./fonts/outfit-latin.woff2')");
    expect(css).toContain("url('./fonts/outfit-latin-ext.woff2')");
    expect(css).toContain('font-weight: 100 900');
    for (const file of ['css/fonts/outfit-latin.woff2', 'css/fonts/outfit-latin-ext.woff2']) {
      expect(fs.statSync(path.join(root, file)).size).toBeGreaterThan(8000);
    }
    expect(read('css/style.css')).toContain("@import './fonts.css'");
  });

  it('embeds the same face in an exported tour', () => {
    const css = EmbeddedTourFonts.faceCss;
    expect(css.match(/@font-face/g)).toHaveLength(2);
    expect(css.match(/data:font\/woff2;base64,/g)).toHaveLength(2);
    expect(css).toContain("font-family:'Outfit'");
    // An embedded face that pointed at a URL would defeat the whole point.
    expect(css).not.toMatch(/https?:\/\//);
  });

  it('an exported package loads no script or style from a third party', () => {
    const exportTemplates = [
      'src/systems/TourTemplates/TourAssets.res',
      'src/systems/TourTemplateHtmlSupportRender.res',
      'src/systems/Exporter/ExporterPackagingTemplates.res',
      'src/systems/Exporter/ExporterPackagingWebIndex.res',
    ];
    const offenders = exportTemplates.filter((file) =>
      /unpkg|jsdelivr|cdn\.|googleapis|gstatic/i.test(read(file)),
    );
    expect(offenders).toEqual([]);
  });
});
