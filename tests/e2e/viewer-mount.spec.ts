/**
 * The tour has to end up with a live panorama viewer, and it has to stay live.
 *
 * Loading a project used to reset the viewer pool after the first scene's
 * viewer had been created, which destroyed the only viewer without changing
 * anything the scene-loading effect watched, so nothing rebuilt it and the
 * tour stayed blank. These tests watch the actual DOM for the canvas Pannellum
 * creates, not a state flag.
 */
import { test, expect } from '@playwright/test';
import path from 'path';
import { setupAIObservability, setupAuthentication } from './ai-helper';
import { loadProjectZipAndWait } from './e2e-helpers';

const FIXTURES = path.resolve(process.cwd(), 'tests/e2e/fixtures');

test.describe('Viewer mounts after a project load', () => {
  // rsbuild compiles on demand, so the first page request in a job is served
  // while the dev server is still building and the app can arrive without its
  // chunks. Warm the server over HTTP, with no browser page involved.
  test.beforeAll(async ({ request }) => {
    await request.get('/builder').catch(() => null);
    await request.get('/static/js/src_Main_bs_js.js').catch(() => null);
    await request.get('/builder').catch(() => null);
  });

  test.beforeEach(async ({ page }) => {
    // If the app ever fails to render, this is what says why: an uncaught throw
    // during render, or a boot that never finishes.
    page.on('pageerror', error => console.log('[viewer-mount pageerror] ' + String(error).slice(0, 400)));
    page.on('response', response => {
      const url = response.url();
      if (url.includes('/api/') && !url.includes('/api/health')) {
        console.log('[viewer-mount response] ' + response.status() + ' ' + url.replace(/^https?:\/\/[^/]+/, '').slice(0, 120));
      }
    });
    page.on('requestfailed', request => {
      const url = request.url();
      if (url.includes('/api/')) {
        console.log('[viewer-mount requestfailed] ' + url.replace(/^https?:\/\/[^/]+/, '').slice(0, 120) + ' ' + String(request.failure()?.errorText));
      }
    });
    page.on('console', message => {
      const text = message.text();
      if (message.type() === 'error' || /crashed|error|INIT|Mounted|boot/i.test(text)) {
        console.log('[viewer-mount console] ' + message.type() + ': ' + text.slice(0, 300));
      }
    });
    await setupAuthentication(page, 'dev-token');
    await setupAIObservability(page);
    await page.goto('/builder');

    // Which element React mounted into, and whether the shell it should have
    // produced is anywhere in the document.
    await page.waitForTimeout(1500).catch(() => {});
    const webglProbe = await page.evaluate(() => {
      const probe = (kind: 'webgl2' | 'webgl') => {
        try {
          const context = document.createElement('canvas').getContext(kind) as WebGLRenderingContext | null;
          if (!context) return { kind, available: false };
          const info = context.getExtension('WEBGL_debug_renderer_info');
          return {
            kind,
            available: true,
            renderer: info ? String(context.getParameter(info.UNMASKED_RENDERER_WEBGL)) : null,
          };
        } catch (error) {
          return { kind, available: false, error: String(error) };
        }
      };
      return [probe('webgl2'), probe('webgl')];
    });
    console.log('[viewer-mount webgl] ' + JSON.stringify(webglProbe));

    const mountProbe = await page.evaluate(() => {
      const apps = Array.from(document.querySelectorAll('#app')).map(el => {
        const box = el.getBoundingClientRect();
        return { children: el.children.length, width: Math.round(box.width), height: Math.round(box.height) };
      });
      const shell = document.querySelector('#app-shell');
      const sidebar = document.querySelector('#sidebar');
      return {
        appElements: apps,
        appShellPresent: !!shell,
        appShellChildren: shell ? shell.children.length : null,
        sidebarPresent: !!sidebar,
        sidebarVisible: sidebar ? (sidebar as HTMLElement).offsetParent !== null : null,
        bodyChildren: document.body.children.length,
      };
    });
    console.log('[viewer-mount mount] ' + JSON.stringify(mountProbe));
  });

  test('first load shows a live panorama and keeps it', async ({ page }) => {
    test.setTimeout(180000);

    // The first test in a cold job pays the dev-server warm-up, so the load
    // gets a longer budget than the default.
    await loadProjectZipAndWait(page, path.join(FIXTURES, 'tour_sim.vt.zip'), 150000);

    // The pool alternates between the two panorama layers, so the live canvas
    // can be in either one; what matters is that the stage has one at all.
    const canvas = page.locator('#viewer-stage canvas');
    await expect(canvas).toHaveCount(1, { timeout: 60000 });

    // The viewer must survive the moment the load finishes, which is when the
    // pool used to be reset and the canvas removed.
    await page.waitForTimeout(3000);
    await expect(canvas).toHaveCount(1);
  });

  test('a second load in the same session also shows a live panorama', async ({ page }) => {
    test.setTimeout(240000);

    await loadProjectZipAndWait(page, path.join(FIXTURES, 'tour_sim.vt.zip'), 90000);
    await expect(page.locator('#viewer-stage canvas')).toHaveCount(1, { timeout: 60000 });

    await loadProjectZipAndWait(page, path.join(FIXTURES, 'tour_linked.vt.zip'), 90000);
    await expect(page.locator('#viewer-stage canvas')).toHaveCount(1, { timeout: 60000 });

    await page.waitForTimeout(3000);
    await expect(page.locator('#viewer-stage canvas')).toHaveCount(1);
  });
});
