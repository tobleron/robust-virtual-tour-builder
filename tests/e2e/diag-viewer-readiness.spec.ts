/**
 * Temporary diagnostic: the browser suite cannot load a panorama on CI, and
 * every spec that needs the viewer then fails downstream. This prints what the
 * browser actually has, so the fix is aimed at a fact instead of a guess.
 * Delete once the viewer loads in CI.
 */
import { test } from '@playwright/test';
import path from 'path';
import { setupAIObservability, setupAuthentication } from './ai-helper';
import { loadProjectZipAndWait } from './e2e-helpers';

test('report viewer capabilities', async ({ page }) => {
  test.setTimeout(180000);

  await setupAuthentication(page, 'dev-token');
  await setupAIObservability(page);

  const gl = await page.evaluate(() => {
    const probe = (kind: 'webgl2' | 'webgl') => {
      try {
        const canvas = document.createElement('canvas');
        const context = canvas.getContext(kind) as WebGLRenderingContext | null;
        if (!context) return { kind, available: false };
        const info = context.getExtension('WEBGL_debug_renderer_info');
        return {
          kind,
          available: true,
          vendor: info ? String(context.getParameter(info.UNMASKED_VENDOR_WEBGL)) : null,
          renderer: info ? String(context.getParameter(info.UNMASKED_RENDERER_WEBGL)) : null,
        };
      } catch (error) {
        return { kind, available: false, error: String(error) };
      }
    };
    return [probe('webgl2'), probe('webgl')];
  });
  console.log('DIAG_WEBGL ' + JSON.stringify(gl));

  await page.goto('/builder');
  await loadProjectZipAndWait(page, path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_sim.vt.zip'), 90000);

  for (let i = 0; i < 12; i++) {
    const probe = await page.evaluate(() => {
      const state = (window as any).store?.getState?.() ?? {};
      const panoramas = Array.from(document.querySelectorAll('[id^="panorama-"]')).map(element => ({
        id: element.id,
        classes: element.className,
        children: Array.from(element.querySelectorAll('*')).slice(0, 6).map(child => child.tagName + '.' + child.className),
      }));
      return {
        scenes: (state.inventory?.scenes ?? []).length,
        activeIndex: state.activeIndex ?? null,
        navigationFsm: state.navigationState?.navigationFsm ?? null,
        panoramas,
      };
    });
    console.log('DIAG_STATE t+' + i + 's ' + JSON.stringify(probe));
    await page.waitForTimeout(2000);
  }

  await page.screenshot({ path: 'test-results/diag-viewer.png' });
});
