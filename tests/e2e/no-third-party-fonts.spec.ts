import { test, expect } from '@playwright/test';
import fs from 'fs';
import path from 'path';
import JSZip from 'jszip';
import {
  loadProjectZipAndWait,
  resetClientState,
  setupAuthentication,
  startPublishExport,
  waitForBuilderShellReady,
} from './e2e-helpers';

/* The builder and every exported tour used to ask Google for Outfit. On a
   machine with a network that looked fine; offline the tour rendered in a
   fallback face, and an "offline" package told the viewer's browser to contact
   Google. These tests check the two places a person actually meets it: the app
   they open and the package they hand over. */

const FONT_HOSTS = ['fonts.googleapis.com', 'fonts.gstatic.com'];
const LINKED_ZIP = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_linked.vt.zip');
const TEXT_ENTRY = /\.(html?|css|js|mjs|json|txt|xml|svg)$/i;

const mentionsFontCdn = (text: string) => FONT_HOSTS.some((host) => text.includes(host));

test.describe('No third-party font fetch', () => {
  test('the builder serves Outfit itself and never asks a font CDN', async ({ page }) => {
    const foreign: string[] = [];
    const fontFiles: string[] = [];
    page.on('request', (request) => {
      const url = request.url();
      if (mentionsFontCdn(url)) foreign.push(url);
      if (/\.woff2(\?|$)/.test(url)) fontFiles.push(url);
    });

    await setupAuthentication(page, 'dev-token');
    await resetClientState(page, { authToken: 'dev-token' });
    await waitForBuilderShellReady(page);

    const faceIsLive = await page.evaluate(async () => {
      await document.fonts.ready;
      const loaded = Array.from(document.fonts).some(
        (face) => face.family.replace(/['"]/g, '') === 'Outfit' && face.status === 'loaded',
      );
      const bodyFamily = getComputedStyle(document.body).fontFamily;
      return { loaded, bodyFamily };
    });

    expect(foreign).toEqual([]);
    expect(fontFiles.length).toBeGreaterThan(0);
    expect(faceIsLive.loaded).toBe(true);
    expect(faceIsLive.bodyFamily).toContain('Outfit');
  });

  test('the built dist names no font CDN', async () => {
    const dist = path.join(process.cwd(), 'dist');
    test.skip(
      !fs.existsSync(dist),
      'dist/ is not built in the browser job; scripts/check-no-third-party-fonts.mjs greps it after the production build',
    );
    const offenders: string[] = [];
    const walk = (dir: string) => {
      for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
        const full = path.join(dir, entry.name);
        if (entry.isDirectory()) {
          walk(full);
        } else if (/\.(html?|css|js|mjs|json|txt|xml|svg)$/i.test(entry.name)) {
          if (mentionsFontCdn(fs.readFileSync(full, 'utf8'))) offenders.push(path.relative(dist, full));
        }
      }
    };
    walk(dist);
    expect(offenders).toEqual([]);
  });

  test('an exported package carries its own face and names no font CDN', async ({ page }) => {
    test.setTimeout(300000);
    await setupAuthentication(page, 'dev-token');
    await resetClientState(page, { authToken: 'dev-token' });
    await waitForBuilderShellReady(page);
    await loadProjectZipAndWait(page, LINKED_ZIP, 90000);

    const download = await startPublishExport(page);
    expect(await download.failure()).toBeNull();
    const downloadPath = await download.path();
    expect(downloadPath).toBeTruthy();
    const zip = await JSZip.loadAsync(fs.readFileSync(downloadPath as string));

    const offenders: string[] = [];
    const htmlEntries: string[] = [];
    const htmlWithEmbeddedFont: string[] = [];
    const viewerPagesWithoutFont: string[] = [];
    for (const [name, entry] of Object.entries(zip.files)) {
      if (entry.dir || !TEXT_ENTRY.test(name)) continue;
      const text = await entry.async('string');
      if (mentionsFontCdn(text)) offenders.push(name);
      const carriesFace = /data:font\/woff2;base64,/.test(text);
      if (/\.html?$/i.test(name)) {
        htmlEntries.push(name);
        if (carriesFace) htmlWithEmbeddedFont.push(name);
        /* Every page that loads the viewer engine is a page a person opens and
           looks at, so it has to carry the face rather than fetch it. */
        if (/pannellum/i.test(text) && !carriesFace) viewerPagesWithoutFont.push(name);
      }
    }

    /* Not just fonts: an exported package must not fetch anything off the
       viewer's machine. Only URLs a browser would actually load count - a
       licence comment in a vendored library or the local-server address printed
       in the file:// warning are text, not requests. */
    const FETCHES_A_URL =
      /(?:<script[^>]+src|<link[^>]+href|<img[^>]+src|<iframe[^>]+src)\s*=\s*["']https?:|url\(\s*["']?https?:|@import[^;]{0,80}https?:/gi;
    const thirdPartyUrls: string[] = [];
    for (const [name, entry] of Object.entries(zip.files)) {
      if (entry.dir || !/\.(html?|css|js|mjs)$/i.test(name)) continue;
      const text = await entry.async('string');
      for (const match of text.matchAll(FETCHES_A_URL)) {
        thirdPartyUrls.push(`${name}: ${match[0].slice(0, 80)}`);
      }
    }

    expect(offenders).toEqual([]);
    expect(thirdPartyUrls, `the package reaches these hosts: ${thirdPartyUrls.join(', ')}`).toEqual([]);
    expect(
      htmlWithEmbeddedFont,
      `no html entry in the package carries the embedded face; entries: ${htmlEntries.join(', ')}`,
    ).not.toEqual([]);
    expect(
      viewerPagesWithoutFont,
      `these viewer pages load pannellum but carry no embedded face: ${viewerPagesWithoutFont.join(', ')}`,
    ).toEqual([]);
  });
});
