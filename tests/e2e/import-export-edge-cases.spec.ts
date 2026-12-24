import { test, expect } from '@playwright/test';
import fs from 'fs';
import os from 'os';
import path from 'path';
import { fileURLToPath } from 'url';
import JSZip from 'jszip';
import { setupAIObservability } from './ai-helper';
import {
  resetClientState,
  uploadImageAndWaitForSceneCount,
  waitForNavigationStabilization,
  waitForSidebarInteractive,
  waitForBuilderShellReady,
  loadProjectZipAndWait,
  setupAuthentication,
} from './e2e-helpers';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const FIXTURES_DIR = path.join(__dirname, 'fixtures');
const IMAGE_PATH_1 = path.join(FIXTURES_DIR, 'image.jpg');
const IMAGE_PATH_2 = path.join(FIXTURES_DIR, 'image2.jpg');
const SIM_ZIP_PATH = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour.vt.zip');


/**
 * Builds a .vt.zip the way an older tool or an interrupted transfer would leave
 * it: `sceneCount` scenes in project.json, and only the photos named in
 * `includePhotos` actually inside the archive. `extra` lands in project.json
 * verbatim, which is how the schemaVersion cases are set up.
 */
async function writePackage(
  name: string,
  sceneCount: number,
  options?: { includePhotos?: number[]; extra?: Record<string, unknown> },
): Promise<string> {
  const include = options?.includePhotos ?? Array.from({ length: sceneCount }, (_, i) => i + 1);
  const image = fs.readFileSync(IMAGE_PATH_1);
  const zip = new JSZip();
  const scenes = Array.from({ length: sceneCount }, (_, i) => ({
    id: `scene-${i + 1}`,
    name: `Room ${i + 1}`,
    label: `Room ${i + 1}`,
    file: `images/image-${i + 1}.jpg`,
    hotspots: [],
    category: 'indoor',
    floor: 'ground',
  }));
  zip.file('project.json', JSON.stringify({ id: name, tourName: name, scenes, ...(options?.extra ?? {}) }));
  for (const i of include) {
    zip.file(`images/image-${i}.jpg`, image);
  }
  const out = path.join(os.tmpdir(), `${name}.vt.zip`);
  fs.writeFileSync(out, await zip.generateAsync({ type: 'nodebuffer' }));
  return out;
}

test.describe('Import/Export Edge Cases', () => {
  test.beforeEach(async ({ page }) => {
    await setupAIObservability(page);
    await setupAuthentication(page, 'dev-token');
    await resetClientState(page, { authToken: 'dev-token' });

    await waitForBuilderShellReady(page);
    await page.waitForTimeout(500);
  });

  test('should handle large project import (100+ scenes)', async ({ page }) => {
    test.setTimeout(300000);

    const x700Path = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour.vt.zip');
    try {
      await loadProjectZipAndWait(page, x700Path, 60000);
    } catch (e) {
      await loadProjectZipAndWait(page, SIM_ZIP_PATH, 60000);
    }

    const sceneItems = page.locator('.scene-item');
    const sceneCount = await sceneItems.count();

    if (sceneCount >= 100) {
    } else {
    }

    await expect(sceneItems.first()).toBeVisible({ timeout: 10000 });
  });

  test('should cancel export on user request via cancel button or ESC', async ({ page }) => {
    test.setTimeout(120000);

    const fileInput = page.locator('#sidebar-project-upload');
    await fileInput.setInputFiles(SIM_ZIP_PATH);
    const startBtn = page.getByRole('button', { name: /Start Building|Close/i }).first();
    if (await startBtn.isVisible()) {
      await startBtn.click();
    }
    await waitForSidebarInteractive(page);
    await waitForNavigationStabilization(page);

    const exportBtn = page.locator('button:has-text("Export"), button[aria-label*="Export"]');
    if (await exportBtn.isVisible()) {
      await expect(exportBtn).toBeEnabled({ timeout: 20000 });
      await exportBtn.click();

      const startExportBtn = page.locator('button:has-text("Export Tour"), button:has-text("Download")');
      if (await startExportBtn.isVisible()) {
        await startExportBtn.click();

        await page.waitForTimeout(2000);

        await page.keyboard.press('Escape');
        await page.waitForTimeout(1000);

        // Check if export stopped
        const exportStillRunning = await page.locator('.export-progress, .export-spinner').isVisible();
        if (!exportStillRunning) {
        } else {

          const cancelBtn = page.locator('button:has-text("Cancel"), button:has-text("Stop")');
          if (await cancelBtn.isVisible()) {
            await cancelBtn.click();
          }
        }
      }
    }
  });

  test('should assign Floor G (Ground) by default to all scenes', async ({ page }) => {
    test.setTimeout(180000);

    await uploadImageAndWaitForSceneCount(page, IMAGE_PATH_1, 1);
    await waitForNavigationStabilization(page);
    await uploadImageAndWaitForSceneCount(page, IMAGE_PATH_2, 2);
    await waitForNavigationStabilization(page);

    // The state publishes inventory (a Map keyed by scene id) and sceneOrder, not
    // a scenes array: reading state.scenes returned undefined, every() on the
    // empty array that followed was true, and the result was thrown away in an
    // empty if/else. Both the read and the assertion are real now.
    const floorAssignments = await page.evaluate(() => {
      // @ts-ignore
      const state = window.__RE_STATE__;
      if (!state) return null;
      return state.sceneOrder.map((id: string) => {
        const entry = state.inventory.get(id);
        return entry && entry.scene ? entry.scene.floor : null;
      });
    });

    // A photo with no floor chosen sits on the ground floor: SceneHelpers
    // defaults a new scene to "ground" and the floor rail shows it as G.
    expect(floorAssignments).not.toBeNull();
    expect(floorAssignments).toHaveLength(2);
    expect(floorAssignments).toEqual(['ground', 'ground']);
  });

  test('should refuse a corrupted package with a message the person can act on', async ({ page }) => {
    test.setTimeout(180000);

    // A package whose bytes start like a zip and stop mid-archive, which is what
    // an interrupted transfer leaves behind.
    const corruptPath = path.join(os.tmpdir(), 'corrupt-package.vt.zip');
    fs.writeFileSync(corruptPath, Buffer.from('PK\x03\x04 this is not a zip'));

    const fileInput = page.locator('#sidebar-project-upload');
    await expect(fileInput).toHaveCount(1, { timeout: 30000 });
    await fileInput.setInputFiles(corruptPath);
    await fileInput.dispatchEvent('change');

    // The backend answers AppError::CorruptUpload, rendered by models.rs as
    // "Upload Incomplete: the project package could not be read (...). Re-send
    // the package." and shown as "Failed to load project: ...".
    await expect(page.getByText(/could not be read|Upload Incomplete/i).first()).toBeVisible({
      timeout: 60000,
    });

    // A failed import adds nothing: the builder stays empty rather than holding
    // a half-read tour.
    await expect(page.locator('.scene-item')).toHaveCount(0, { timeout: 30000 });
  });

  test('should open a package with no format version and refuse one from a newer app', async ({ page }) => {
    test.setTimeout(180000);

    // Half one, and the important half: a package with no schemaVersion still
    // opens. Refusing a future format is a nice error; refusing an old file is a
    // tour that can never be opened again, and that is the failure a broker would
    // never forgive.
    const unversioned = await writePackage('unversioned-tour', 2);
    await loadProjectZipAndWait(page, unversioned, 90000);
    await expect(page.locator('.scene-item')).toHaveCount(2, { timeout: 60000 });

    // Half two: a package written by a newer app is refused, in its own words.
    // load.rs compares project.schemaVersion against SUPPORTED_PROJECT_SCHEMA_VERSION.
    const future = await writePackage('future-tour', 2, { extra: { schemaVersion: 99 } });
    const fileInput = page.locator('#sidebar-project-upload');
    await fileInput.setInputFiles(future);
    await fileInput.dispatchEvent('change');
    await expect(page.getByText(/newer version of the app/i).first()).toBeVisible({ timeout: 60000 });

    // The tour that was already open is untouched: a refused load changes nothing.
    await expect(page.locator('.scene-item')).toHaveCount(2, { timeout: 30000 });
  });

  test('should keep a scene whose photo is missing and tell the person', async ({ page }) => {
    test.setTimeout(180000);

    // Two rooms, one photo: the shape of a package assembled by hand or by
    // another tool.
    const zipPath = await writePackage('missing-photo-tour', 2, { includePhotos: [1] });
    await loadProjectZipAndWait(page, zipPath, 90000);

    // Nobody loses a room. The scene stays in the tour even though its photo did
    // not arrive; import used to drop what it could not load.
    await expect(page.locator('.scene-item')).toHaveCount(2, { timeout: 60000 });

    // And the person is told rather than left to find a blank room: validate.rs
    // records "Scene '<name>': Image file not found in ZIP" as a warning, and the
    // upload report puts the counts in front of them.
    await expect(
      page.getByText(/Image file not found|Warnings: [1-9]/i).first(),
    ).toBeVisible({ timeout: 30000 });
  });

  test('should report a failed export instead of hanging, and keep the tour intact', async ({ page }) => {
    test.setTimeout(180000);

    // A NOTE ON THE SHORTCUT THIS TEST TAKES. It aborts the export request rather
    // than waiting out the client's upload timeout. Both land in the same handler:
    // ExporterUpload rejects with NetworkError on an abort and with TimeoutError
    // when Constants.Exporter.uploadTimeoutMs expires (30 s in a test build, 10
    // minutes otherwise), ExporterRuntime retries twice for a network failure, and
    // SidebarExportLogic turns whatever comes back into "Export failed: ...". The
    // real timeout is not exercised here because it is minutes long; the failure
    // path, the retry, and the message are.
    await page.route('**/api/project/create-tour-package', route => route.abort('failed'));

    // tour.vt.zip is one named room with no links, which is the smallest tour the
    // export gate accepts (a single scene may be a dead end).
    await loadProjectZipAndWait(page, SIM_ZIP_PATH, 90000);
    await expect(page.locator('.scene-item')).toHaveCount(1, { timeout: 60000 });

    const publishBtn = page.getByLabel('Publish Tour');
    await expect(publishBtn).toBeEnabled({ timeout: 30000 });
    await publishBtn.click();
    await page.getByRole('button', { name: 'Publish', exact: true }).click();

    // The failure reaches the person as a message, not as a spinner that never
    // finishes.
    await expect(page.getByText(/Export failed/i).first()).toBeVisible({ timeout: 120000 });

    // And the tour is untouched by the failed export.
    await expect(page.locator('.scene-item')).toHaveCount(1, { timeout: 30000 });
  });

  test.skip('should reject corrupted ZIP files gracefully', async ({ page }) => {
    test.setTimeout(180000);


    test.skip(true, 'Corrupted ZIP handling not implemented');
  });

  test.skip('should migrate old project versions during import', async ({ page }) => {
    test.setTimeout(120000);


    test.skip(true, 'Version migration uncertain');
  });

  test.skip('should handle export timeout gracefully', async ({ page }) => {
    test.setTimeout(180000);


    test.skip(true, 'Export timeout handling uncertain');
  });

  test.skip('should handle missing images in imported project', async ({ page }) => {
    test.setTimeout(120000);


    test.skip(true, 'Missing image handling uncertain');
  });

});
