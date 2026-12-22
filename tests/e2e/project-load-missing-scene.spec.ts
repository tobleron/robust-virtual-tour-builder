import { test, expect } from '@playwright/test';
import { setupAIObservability, setupAuthentication } from './ai-helper';

/**
 * A scene whose photo cannot be loaded used to leave the navigation FSM in its
 * error state, which the project-load readiness predicate can never satisfy.
 * The load warned "the viewer is still settling", which points at the viewer
 * instead of the missing photo. The load must name the failed photo.
 * The readiness timeout itself is still waited out; making the wait notice the
 * error state is separate follow-up work.
 */
test('a scene photo that fails to load is reported instead of a slow viewer', async ({ page }) => {
  test.setTimeout(120000);
  await setupAuthentication(page, 'dev-token');
  await setupAIObservability(page);
  await page.goto('/builder');
  await page.evaluate(async () => {
    localStorage.clear();
    sessionStorage.clear();
    const dbs = await window.indexedDB.databases();
    dbs.forEach((db) => { if (db.name) window.indexedDB.deleteDatabase(db.name); });
  });
  await page.reload();
  await page.locator('.scene-item').first().waitFor({ timeout: 60000 }).catch(() => {});

  await page.evaluate(async () => {
    const scenes = [0, 1].map((i) => ({
      id: `scene-${i}`,
      name: `Room ${i}`,
      label: `Room ${i}`,
      // Served from the app root, so Pannellum requests it directly and the
      // server answers 404: the load fails the way a lost photo file does.
      file: '/images/__missing-panorama__.jpg',
      hotspots: [],
      quality: { score: 9.0, stats: { avgLuminance: 120 } },
      colorGroup: '1',
    }));
    await (window as any).__VTB_LOAD_SAVED_PROJECT__(
      'missing-scene-session',
      { id: 'missing-scene', tourName: 'Missing Scene', scenes },
      'Missing Scene',
    );
  });
  await expect
    .poll(async () => page.evaluate(() => document.body.innerText || ''), { timeout: 20000 })
    .toMatch(/scene photo did not load/i);

  const bodyText = await page.evaluate(() => document.body.innerText || '');
  expect(bodyText).not.toMatch(/viewer is still settling/i);
});
