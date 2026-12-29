import { test, expect } from '@playwright/test';
import path from 'path';
import fs from 'fs';
import { fileURLToPath } from 'url';
import { setupAIObservability, setupAuthentication } from './ai-helper';
import { clickStartBuildingIfVisible, loadProjectZipAndWait, waitForSidebarInteractive } from './e2e-helpers';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const FIXTURES_DIR = path.join(__dirname, 'fixtures');
const IMAGE_PATH_1 = path.join(FIXTURES_DIR, 'image.jpg');
const IMAGE_PATH_2 = path.join(FIXTURES_DIR, 'image2.jpg');

async function handleUpload(page, imagePath, expectedSceneIndex) {
  const fileInput = page.locator('input[type="file"][accept="image/jpeg,image/png,image/webp"]');
  await fileInput.setInputFiles([imagePath]);

  try {
    await clickStartBuildingIfVisible(page, 90000);
    await waitForSidebarInteractive(page, 90000);
  } catch (e) {
  }

  await expect(page.locator('.scene-item').nth(expectedSceneIndex)).toBeVisible({ timeout: 90000 });
}

test.describe('Project Persistence: Save -> Load Recovery', () => {
  test.beforeEach(async ({ page }) => {
    await setupAuthentication(page, 'dev-token');
    await setupAIObservability(page);
    await page.goto('/builder');
    await page.evaluate(async () => {
      localStorage.clear();
      sessionStorage.clear();
      const dbs = await window.indexedDB.databases();
      dbs.forEach(db => { if (db.name) window.indexedDB.deleteDatabase(db.name); });
    });
    await page.reload();
    await page.waitForLoadState('networkidle');
  });

  test('should persist project data through save/load cycle', async ({ page }) => {
    test.setTimeout(300000);

    // 1. Create Project with 2 scenes
    await handleUpload(page, IMAGE_PATH_1, 0);
    await handleUpload(page, IMAGE_PATH_2, 1);

    // Add a hotspot to Scene 1
    await page.locator('.scene-item').nth(0).click();
    await page.waitForTimeout(2000); // Wait for viewer stabilization
    const viewer = page.locator('#viewer-stage');
    const box = await viewer.boundingBox();

    await page.keyboard.down('Alt');
    if (box) await page.mouse.click(box.x + box.width / 2, box.y + box.height / 2);
    await page.keyboard.up('Alt');

    await expect(page.getByText('Link Destination')).toBeVisible();
    await page.selectOption('#link-target', { index: 1 });
    await page.getByRole('button', { name: 'Save Link' }).click();
    await expect(page.getByText('Link Destination')).toBeHidden();

    // 2. Save Project (Download)
    //
    // The sidebar Save button opens a chooser (SidebarActionsSupport.saveModalConfig):
    // a server save writes a snapshot on the backend and downloads nothing, so the
    // old code that waited for a download on that click hung until the 30s timeout.
    // The round trip this test needs is the offline package, which is the only
    // branch that streams a .vt.zip to the browser (DownloadSystem.saveBlob).
    const saveBtn = page.getByRole('button', { name: 'Save to Server', exact: true });
    await expect(saveBtn).toBeVisible();
    await saveBtn.click();

    const downloadPromise = page.waitForEvent('download', { timeout: 60000 });
    await page.getByRole('button', { name: 'Save Offline (.vt.zip)' }).click();
    const download = await downloadPromise;
    const savePath = path.join(__dirname, 'temp_saved_project.zip');
    await download.saveAs(savePath);

    /* 3. Start a new tour.
       Wiping storage and reloading does not give an empty builder any more: the
       app reopens the tour it had open, from the server, which is the fix that
       stopped a broker landing in a blank builder beside their real tour. The
       app's own way to an empty tour is the New button, and it asks first. */
    await page.getByLabel('New').click();
    await page.getByRole('button', { name: /Discard & New/i }).click();
    await expect(page.locator('.scene-item')).toHaveCount(0, { timeout: 30000 });

    /* 4. Load Project (Upload Zip).
       The builder has one way in for a package - the hidden #sidebar-project-upload
       input that loadProjectZipAndWait drives - and this test's own selector for it
       had drifted, so it fell through to a "Load" button that opens no chooser and
       sat there until the 30s filechooser timeout. */
    await loadProjectZipAndWait(page, savePath);

    // 5. Verify Restoration
    await expect(page.locator('.scene-item').nth(0)).toBeVisible({ timeout: 30000 });
    await expect(page.locator('.scene-item').nth(1)).toBeVisible();

    /* Verify the hotspot survived the round trip. The scenes hook publishes
       what the app holds; reading __RE_STATE__.inventory by scene id returns
       undefined because that inventory is a Belt map, which is how this suite
       spent weeks reporting "no floor" about scenes that had one. */
    const hasHotspots = await page.evaluate(() => {
      // @ts-ignore
      const scenes = window.__VTB_SCENES__;
      if (!scenes) return null;
      return scenes.some((s: any) => typeof s.hotspots === 'number' && s.hotspots > 0);
    });
    expect(hasHotspots, 'the app must publish its scenes on window.__VTB_SCENES__').not.toBeNull();
    expect(hasHotspots).toBeTruthy();

    // Cleanup
    if (fs.existsSync(savePath)) {
      fs.unlinkSync(savePath);
    }
  });
});
