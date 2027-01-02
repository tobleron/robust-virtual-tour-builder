import { test, expect } from '@playwright/test';
import path from 'path';
import { loadProjectZipAndWait, resetClientState, setupAuthentication, waitForBuilderShellReady } from './e2e-helpers';

const LINKED_ZIP = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_linked.vt.zip');

/**
 * A viewer whose context cannot hold a texture must not be the one the app keeps.
 *
 * A context created before the GPU process is ready reports MAX_TEXTURE_SIZE 0.
 * Pannellum then refuses every panorama for the life of the page ("this panorama
 * is too big for your device"), the viewer never reports ready, the teaser waits
 * out its 30 seconds and the simulation never completes - measured on CI, where
 * the same page produced 0px at the load and 8192 from a fresh context minutes
 * later.
 *
 * A real GPU cannot be asked to produce that on demand, so the app reads its
 * capability through a seam: a spec can hand it a sequence of readings. This one
 * gives it 0 for the first viewer and the truth afterwards, and requires the app
 * to have seen the zero, recreated the viewer, and carried on with a live one.
 */
test('a zero-capability viewer context is replaced, not carried', async ({ page }) => {
  test.setTimeout(240000);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await page.addInitScript(() => {
    (window as any).__VTB_FORCE_MAX_TEXTURE_SEQUENCE__ = [0];
  });
  await waitForBuilderShellReady(page);
  await loadProjectZipAndWait(page, LINKED_ZIP, 90000);

  await expect(page.locator('#panorama-a canvas')).toHaveCount(1, { timeout: 60000 });

  const readings = await page.evaluate(() => (window as any).__VTB_VIEWER_CONTEXT__ || []);
  const sizes = readings.map((entry: any) => entry.maxTextureSize);
  expect(sizes[0], `first capability reading was not the forced zero: ${JSON.stringify(sizes)}`).toBe(0);
  expect(
    sizes.some((size: number) => typeof size === 'number' && size !== 0),
    `the viewer was never re-created after the zero reading: ${JSON.stringify(sizes)}`,
  ).toBe(true);
  /* The panorama on screen is the point: a replaced viewer that still cannot
     render is not a recovery. */
  await expect
    .poll(
      async () =>
        page.evaluate(() => {
          const canvas = document.querySelector('#panorama-a canvas') as HTMLCanvasElement | null;
          return canvas ? canvas.width * canvas.height : 0;
        }),
      { timeout: 30000 },
    )
    .toBeGreaterThan(0);
});
