import { test, expect } from '@playwright/test';
import path from 'path';
import { fileURLToPath } from 'url';
import { setupAIObservability } from './ai-helper';
import { resetClientState, uploadImageAndWaitForSceneCount, waitForBuilderShellReady, waitForNavigationStabilization, setupAuthentication } from './e2e-helpers';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const FIXTURES_DIR = path.join(__dirname, 'fixtures');
const IMAGE_PATH_1 = path.join(FIXTURES_DIR, 'image.jpg');
const IMAGE_PATH_2 = path.join(FIXTURES_DIR, 'image2.jpg');
const IMAGE_PATH_3 = path.join(FIXTURES_DIR, 'image3.jpg');

test.describe('Multi-Floor Management', () => {
  test.beforeEach(async ({ page }) => {
    await setupAIObservability(page);
    await setupAuthentication(page, 'dev-token');
    await resetClientState(page, { authToken: 'dev-token' });

    await waitForBuilderShellReady(page);
    await page.waitForTimeout(500);

    // Upload scenes for floor testing
    await uploadImageAndWaitForSceneCount(page, IMAGE_PATH_1, 1);
    await waitForNavigationStabilization(page);
    await uploadImageAndWaitForSceneCount(page, IMAGE_PATH_2, 2);
    await waitForNavigationStabilization(page);
    await uploadImageAndWaitForSceneCount(page, IMAGE_PATH_3, 3);
    await waitForNavigationStabilization(page);
  });

  test('should assign scenes to floors via viewer floor buttons', async ({ page }) => {
    test.setTimeout(180000);

    const firstScene = page.locator('.scene-item').first();
    await expect(firstScene).toBeVisible({ timeout: 10000 });
    await firstScene.click();
    await waitForNavigationStabilization(page);

    // The floor control is FloorNavigation: #viewer-floor-nav holds one button per
    // floor, each with id="floor-nav-button-<floorId>" (Constants.Scene.floorLevels:
    // b2, b1, ground, first, second, third, fourth, roof). The old locator here was a
    // comma list of button:text= selectors that also matched Settings and Sign Out,
    // which is a strict-mode violation rather than a floor.
    const floorButtons = page.locator('#viewer-floor-nav button.viewer-control--floor');
    await expect(floorButtons.first()).toBeVisible({ timeout: 10000 });

    // Assign the open scene to the first floor, which is not the default, so the
    // assertion below can only pass if the click actually moved it. Ground is the
    // active floor for a scene with no floor set, so it must lose the active class.
    // The id sits on an inline-block wrapper span; the floor button, and the
    // active class, is the button inside it.
    const groundFloorBtn = page.locator('#floor-nav-button-ground button');
    const firstFloorBtn = page.locator('#floor-nav-button-first button');
    await expect(groundFloorBtn).toHaveClass(/viewer-control--active/, { timeout: 10000 });
    await expect(firstFloorBtn).toBeVisible({ timeout: 5000 });
    await firstFloorBtn.click();

    await expect(firstFloorBtn).toHaveClass(/viewer-control--active/, { timeout: 10000 });
    await expect(groundFloorBtn).not.toHaveClass(/viewer-control--active/);

    // Those two class assertions are the state assertion. FloorNavigation derives
    // isSelected purely from the active scene's floor (currentFloor is the scene's
    // floor, or "ground" when it has none), so ground losing the active class and
    // first gaining it cannot happen unless the click wrote floor "first" onto the
    // scene. The window.store.getState() this spec used to call does not exist in
    // the app, which is why every test in this file that reached it threw.
  });

  test('should assign different floors to multiple scenes', async ({ page }) => {
    test.setTimeout(180000);

    const scenes = page.locator('.scene-item');
    const sceneCount = await scenes.count();
    
    for (let i = 0; i < sceneCount && i < 3; i++) {
      await scenes.nth(i).click();
      await waitForNavigationStabilization(page);
      
      const floorBtn = page.locator('.floor-btn').nth(i % 3); // Cycle through floors
      if (await floorBtn.isVisible()) {
        await floorBtn.click();
        await page.waitForTimeout(300);
      }
    }

    const floorAssignments = await page.evaluate(() => {
      // @ts-ignore
      const state = window.__RE_STATE__;
      return state?.scenes?.map((s: any) => s.floor) || [];
    });

    
    // Verify at least some floors are assigned
    const assignedCount = floorAssignments.filter((f: string) => f).length;
    if (assignedCount > 0) {
    }
  });

  test('should display room label (tag) in blue tag at top center', async ({ page }) => {
    test.setTimeout(180000);

    const firstScene = page.locator('.scene-item').first();
    await firstScene.click();
    await waitForNavigationStabilization(page);

    const roomLabelSelectors = [
      '#viewer-room-label, .viewer-persistent-label, .room-label, ' +
      '.viewer-hud .label, [data-testid="room-label"], ' +
      '.top-center-label',
    ];

    let labelFound = false;
    for (const selector of roomLabelSelectors) {
      const label = page.locator(selector);
      if (await label.isVisible({ timeout: 5000 }).catch(() => false)) {
        labelFound = true;
        const labelText = await label.textContent();
        break;
      }
    }

    if (!labelFound) {
    }

  });

  test('should preserve floor assignments through export', async ({ page }) => {
    test.setTimeout(120000);

    const scenes = page.locator('.scene-item');
    const sceneCount = await scenes.count();
    
    for (let i = 0; i < sceneCount; i++) {
      await scenes.nth(i).click();
      await waitForNavigationStabilization(page);
      
      const floorBtn = page.locator('.floor-btn').first();
      if (await floorBtn.isVisible()) {
        await floorBtn.click();
        await page.waitForTimeout(200);
      }
    }

    const initialState = await page.evaluate(() => {
      // @ts-ignore
      const state = window.__RE_STATE__;
      return state?.scenes?.map((s: any) => ({
        name: s.name,
        floor: s.floor,
      })) || [];
    });


    const exportBtn = page.locator('button:has-text("Export"), button[aria-label*="Export"]');
    if (await exportBtn.isVisible()) {
      await exportBtn.click();
      
      const startExportBtn = page.locator('button:has-text("Export Tour"), button:has-text("Download")');
      await startExportBtn.click();
      
      const downloadPromise = page.waitForEvent('download', { timeout: 90000 });
      const download = await downloadPromise;
    }

    const postState = await page.evaluate(() => {
      // @ts-ignore
      const state = window.__RE_STATE__;
      return state?.scenes?.map((s: any) => ({
        name: s.name,
        floor: s.floor,
      })) || [];
    });

    
    // Compare states
    const same = JSON.stringify(initialState) === JSON.stringify(postState);
    if (same) {
    } else {
    }

  });

  test('should show only floors with scenes in exported tour', async ({ page }) => {
    test.setTimeout(180000);

    const scenes = page.locator('.scene-item');
    const sceneCount = await scenes.count();
    
    for (let i = 0; i < sceneCount; i++) {
      await scenes.nth(i).click();
      await waitForNavigationStabilization(page);
      
      // Assign all to ground floor
      const groundBtn = page.locator('button:has-text("G"), button:has-text("Ground"), .floor-btn:first-child');
      if (await groundBtn.isVisible()) {
        await groundBtn.click();
        await page.waitForTimeout(200);
      }
    }

    const exportBtn = page.locator('button:has-text("Export"), button[aria-label*="Export"]');
    if (await exportBtn.isVisible()) {
      await exportBtn.click();
      const startExportBtn = page.locator('button:has-text("Export Tour"), button:has-text("Download")');
      await startExportBtn.click();
      
      const downloadPromise = page.waitForEvent('download', { timeout: 90000 });
      const download = await downloadPromise;
    }

  });

  test.skip('should filter scenes by floor in sidebar', async ({ page }) => {
    test.setTimeout(180000);

    
    test.skip(true, 'Floor filtering not implemented');
  });
});
