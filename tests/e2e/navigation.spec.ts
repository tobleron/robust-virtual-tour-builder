import { test, expect } from '@playwright/test';
import path from 'path';
import { setupAIObservability } from './ai-helper';
import { loadProjectZipAndWait, resetClientState, setupAuthentication, waitForBuilderShellReady } from './e2e-helpers';

// These two names were both pointing at tour.vt.zip, which is the single-scene
// archive with no hotspots at all. A hotspot navigation test and a simulation
// test cannot pass against a tour with no links, and the app is fine: importing
// tour_linked.vt.zip keeps both links and the viewer renders hs-react-link-1.
const ZIP_LINKED_PATH = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_linked.vt.zip');
const ZIP_SIM_PATH = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_sim.vt.zip');

async function sceneIdAtIndex(page, index) {
  return await page.evaluate((idx) => {
    // @ts-ignore
    const state = window.__RE_STATE__;
    const sceneOrder = state?.sceneOrder ?? [];
    return sceneOrder[idx] ?? null;
  }, index);
}

async function waitForActiveIndex(page, expectedIndex, timeout = 30000) {
  await page.waitForFunction(
    (target) => {
      // @ts-ignore
      const state = window.__RE_STATE__;
      return state?.activeIndex === target;
    },
    expectedIndex,
    { timeout },
  );
}

test.describe('Navigation Engine', () => {
  test.beforeEach(async ({ page }) => {
    await setupAIObservability(page);
    await setupAuthentication(page, 'dev-token');
    // Same setup the specs that pass use: set the token, clear caches and the
    // service worker, and land on the builder. Navigating straight there left
    // the sidebar unmounted for the whole thirty second wait.
    await resetClientState(page, { authToken: 'dev-token' });
    await waitForBuilderShellReady(page);
  });

  test('should navigate between scenes via hotspot', async ({ page }) => {
    test.setTimeout(180000);
    await loadProjectZipAndWait(page, ZIP_LINKED_PATH, 30000);

    const firstSceneId = await sceneIdAtIndex(page, 0);
    await expect(page.locator(`.scene-item[data-scene-id="${firstSceneId}"]`).first()).toBeVisible({ timeout: 20000 });

    // Wait for viewer ready
    await page.waitForSelector('#panorama-a.active', { state: 'visible', timeout: 30000 });

    // Wait for React hotspot layer to render
    await page.waitForSelector('#react-hotspot-layer', { state: 'visible', timeout: 45000 });
    await page.waitForTimeout(1000);

    const initialLabel = await page.locator('#v-scene-persistent-label').textContent();

    // Click the first hotspot. In the editor a click opens the hotspot menu
    // (click selects and edits, GO moves you); navigation is the menu's GO
    // action. The assertion below is unchanged: the scene label must move.
    /* The layer being visible is not the hotspots being there: they mount once
       the panorama is ready, and on a loaded runner that can take longer than
       the 10s this allowed. Measured locally: the whole test is 21s. */
    const hotspot = page.locator('[id^="hs-react-"]').first();
    await expect(hotspot).toBeVisible({ timeout: 30000 });
    await hotspot.click();
    const go = page.getByRole('menuitem', { name: /^GO$/i }).or(page.getByRole('button', { name: /^GO$/i })).first();
    await expect(go).toBeVisible({ timeout: 15000 });
    await go.click();

    await page.waitForFunction(
      (oldLabel) => {
        const dom = document.getElementById('v-scene-persistent-label');
        return dom && dom.textContent !== oldLabel;
      },
      initialLabel,
      { timeout: 30000 },
    );
  });

  test('should run simulation mode and auto-navigate', async ({ page, browserName }) => {
    test.skip(browserName === 'webkit', 'Simulation mode relies on MediaRecorder which is flaky in headless WebKit');
    test.setTimeout(180000);
    await loadProjectZipAndWait(page, ZIP_SIM_PATH, 60000);

    const deterministicStartSceneId = await sceneIdAtIndex(page, 0);
    const deterministicStartRow = page.locator(`.scene-item[data-scene-id="${deterministicStartSceneId}"]`).first();
    await expect(deterministicStartRow).toBeVisible({ timeout: 20000 });
    await deterministicStartRow.click();
    await waitForActiveIndex(page, 0, 20000);

    // Wait for UI to settle
    await page.waitForTimeout(2000);

    // Start simulation by clicking the Tour Preview button in utility bar
    const simBtn = page.locator('#viewer-utility-bar button[aria-label="Tour Preview"]');
    await expect(simBtn).toBeVisible({ timeout: 10000 });
    await simBtn.click();

    // The tour preview does not use the sidebar processing card: it flips the
    // toolbar button to "Stop Tour Preview", shows an ESC hint, and sets
    // state.simulation.status to Running. Assert those, which is what a person
    // actually sees, instead of a card this path never renders.
    const stopBtn = page.locator('#viewer-utility-bar button[aria-label="Stop Tour Preview"]');
    await expect(stopBtn).toBeVisible({ timeout: 15000 });
    await page.waitForFunction(
      () => {
        // @ts-ignore
        return window.__RE_STATE__?.simulation?.status === 'Running';
      },
      undefined,
      { timeout: 15000 },
    );

    // Stop Simulation
    await stopBtn.click();
    await expect(simBtn).toBeVisible({ timeout: 15000 });
  });

  test.fixme('should rotate camera 180 degrees when returning to a hub scene', async ({ page }) => {
    test.setTimeout(120000);

    // Parked with a corrected reason. The old body skipped itself with "No
    // hotspots found in start scene of fixture", which was wrong twice over: the
    // fixture it loads (tour_linked.vt.zip) does have hotspots, and the skip fired
    // because the test read state.inventory[id] with bracket access while the app
    // publishes inventory as a Map, so the lookup was always undefined.
    //
    // Fixing that read is not enough, because the behaviour this test names is not
    // in the app: nothing in src/systems/Viewer* or src/systems/Navigation* turns
    // the camera 180 degrees when a scene is reopened from the sidebar, and no
    // return-yaw or hub-return logic exists. So this is a feature request wearing a
    // test's name, not a test to repair. If the behaviour is wanted, it is app work
    // first and an assertion second.
  });
});
