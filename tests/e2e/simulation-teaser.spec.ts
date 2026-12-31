import { test, expect } from '@playwright/test';
import path from 'path';
import { fileURLToPath } from 'url';
import { setupAIObservability, setupAuthentication } from './ai-helper';
import { loadProjectZipAndWait } from './e2e-helpers';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const FIXTURES_DIR = path.join(__dirname, 'fixtures');
// These tests assert that simulation advances, which needs a tour with links.
// tour.vt.zip is a single scene with none; tour_sim.vt.zip has three scenes with
// a hotspot each, and simulation walks them.
const SIM_ZIP_PATH = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_sim.vt.zip');

test.describe('Simulation & Teaser', () => {
  test.beforeEach(async ({ page }) => {
    await setupAuthentication(page, 'dev-token');
    await setupAIObservability(page);
    await page.goto('/builder');

    // Clear state
    await page.evaluate(async () => {
      localStorage.clear();
      sessionStorage.clear();
      const dbs = await window.indexedDB.databases();
      dbs.forEach(db => { if (db.name) window.indexedDB.deleteDatabase(db.name); });
    });
    await page.reload();

    await loadProjectZipAndWait(page, SIM_ZIP_PATH, 60000);
  });

  test('should run autopilot simulation', async ({ page }) => {
    /* The whole test takes 28s locally, load included, and the advance happens
       within ~20s of the click. On a CI runner several times slower the old
       120s ceiling cut it off with activeIndex still on the first room, which
       reads as "simulation never advanced" when it means "not yet". */
    test.setTimeout(240000);

    const simBtn = page.locator('#viewer-utility-bar button:has([class*="lucide-play"])');
    await expect(simBtn).toBeVisible();
    await simBtn.click();

    // Verify simulation is running (button should change to Square)
    const stopBtn = page.locator('#viewer-utility-bar button:has([class*="lucide-square"])');
    await expect(stopBtn).toBeVisible();

    // Wait for at least one transition
    // Wait for at least one scene to be active
    await expect(page.locator('.scene-item.active')).toBeVisible({ timeout: 15000 });

    const initialActiveIndex = await page.evaluate(() => (window as any).__RE_STATE__?.activeIndex ?? -1);
    expect(initialActiveIndex).not.toBe(-1);

    await expect(async () => {
      const state = await page.evaluate(() => (window as any).__RE_STATE__);
      expect(state?.activeIndex).not.toBe(initialActiveIndex);
      expect(state?.activeIndex).not.toBe(-1);
    }).toPass({ timeout: 180000 });

    await stopBtn.click();
    await expect(simBtn).toBeVisible();
  });

  test('should run auto teaser and download', async ({ page }) => {
    test.setTimeout(300000);

    const teaserBtn = page.getByLabel('Create Teaser');
    await expect(teaserBtn).toBeVisible();
    // The button is disabled until the tour has three links between rooms
    // (SidebarActions gate). tour_sim has three, so wait for the enabled state
    // rather than clicking a dead button and blaming the overlay.
    await expect(teaserBtn).toBeEnabled({ timeout: 60000 });
    await teaserBtn.click();

    // Create Teaser opens the "Teaser Settings" modal; generation starts from
    // its "Generate Teaser" button (SidebarActionsSupport.teaserModalConfig),
    // and #teaser-overlay only exists once startRecording has run
    // (TeaserRecorder.res:331).
    await page.getByRole('button', { name: 'Generate Teaser' }).click();

    // The running teaser shows itself in the sidebar processing card with a
    // frame counter. #teaser-overlay is not the signal: that element is created
    // by TeaserRecorder.startRecording, which only the MediaRecorder fallback
    // calls - the WebCodecs path renders frames without it (measured: a full
    // 1056-frame run with no #teaser-overlay in the document at any sample).
    const progressCard = page.locator('.sidebar-processing-card');
    await expect(progressCard).toBeVisible({ timeout: 20000 });
    await expect(progressCard).toContainText(/Rendering frame \d+ \/ \d+/i, { timeout: 20000 });

    const downloadPromise = page.waitForEvent('download', { timeout: 240000 });

    const download = await downloadPromise;
    const filename = download.suggestedFilename();
    expect(filename).toMatch(/\.(webm|mp4)$/);
    expect(await download.failure()).toBeNull();
  });

  test('should enforce one auto-forward link per scene', async ({ page }) => {
    test.setTimeout(180000);

    // Auto-forward is not set in the link dialog: the link dialog has no such
    // control (LinkModal sends isAutoForward: None). It is a toggle on the
    // hotspot's own action menu, reached by clicking the hotspot's centre
    // control, and the validation lives there too (HotspotActionMenu
    // handleToggleAutoForward). Measured 9:47pm: the centre control opens the
    // menu, the toggle reads MANUAL, and clicking it says "Auto-forward: ENABLED".
    const centreControls = page.locator('.hs-hotspot-control--center');

    // Scene 1 already has one hotspot in this fixture. Turn its auto-forward on.
    await centreControls.first().click();
    const toggle = page.locator('[title="Toggle Auto-Forward"]').first();
    await expect(toggle).toBeVisible({ timeout: 10000 });
    await toggle.click();
    await expect(page.locator('text=/Auto-forward: ENABLED/i').first()).toBeVisible({ timeout: 10000 });

    // Add a second hotspot to the same scene, the way the app makes one: Alt
    // click on the stage opens the link dialog.
    const box = await page.locator('#viewer-stage').boundingBox();
    const x = Math.round((box?.width ?? 800) * 0.7);
    const y = Math.round((box?.height ?? 500) * 0.5);
    await page.keyboard.down('Alt');
    await page.locator('#viewer-stage').click({ position: { x, y } });
    await page.keyboard.up('Alt');
    await expect(page.locator('[role="dialog"]')).toBeVisible({ timeout: 15000 });
    await page.selectOption('#link-target', { index: 2 });
    await page.getByRole('button', { name: 'Save Link' }).click();
    await expect(page.locator('[role="dialog"]')).toBeHidden({ timeout: 15000 });

    // Asking the second hotspot to auto-forward must be refused, and say why.
    // Pick the control nearest where the second hotspot was placed rather than
    // by index: the DOM order of the controls is not the order they sit in the
    // scene, and clicking the wrong one toggles the first hotspot off instead.
    await expect(centreControls.first()).toBeVisible({ timeout: 15000 });
    const wantedX = (box?.x ?? 0) + x;
    const wantedY = (box?.y ?? 0) + y;
    let target = centreControls.first();
    let best = Infinity;
    for (let i = 0; i < (await centreControls.count()); i++) {
      const candidate = centreControls.nth(i);
      const b = await candidate.boundingBox();
      if (!b) continue;
      const distance = Math.hypot(b.x + b.width / 2 - wantedX, b.y + b.height / 2 - wantedY);
      if (distance < best) {
        best = distance;
        target = candidate;
      }
    }
    await target.click();
    const secondToggle = page.locator('[title="Toggle Auto-Forward"]').first();
    await expect(secondToggle).toBeVisible({ timeout: 10000 });
    await secondToggle.click();
    await expect(page.locator('text=/Only one auto-forward link per scene/i').first()).toBeVisible({ timeout: 10000 });
  });
});
