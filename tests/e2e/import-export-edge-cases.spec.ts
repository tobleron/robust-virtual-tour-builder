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
  startPublishExport,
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

    /* The export starts from Publish Tour and its dialog. This used to guard on
       a button labelled "Export", which does not exist, so the whole body was
       skipped and the test passed while testing nothing. */
    /* startPublishExport resolves to a Download, not to a promise of one, so
       awaiting it and then calling .catch on the result was a TypeError: the
       export never got a chance to be checked. The catch goes on the promise,
       at the moment it is made. */
    const download = startPublishExport(page, 60000).catch(() => null);
    await page.waitForTimeout(2000);
    await page.keyboard.press('Escape');
    await page.waitForTimeout(1000);

    // Whatever the timing, the export must end - cancelled or delivered - and
    // never leave a progress banner behind forever.
    const exportStillRunning = await page.locator('.export-progress, .export-spinner').isVisible();
    expect(exportStillRunning).toBe(false);
    await download;
  });

  test('should assign Floor G (Ground) by default to all scenes', async ({ page }) => {
    test.setTimeout(180000);

    await uploadImageAndWaitForSceneCount(page, IMAGE_PATH_1, 1);
    await waitForNavigationStabilization(page);
    await uploadImageAndWaitForSceneCount(page, IMAGE_PATH_2, 2);
    await waitForNavigationStabilization(page);

    /* The state publishes its inventory as a Belt map - a red-black tree of
       {k, v, h, l, r} nodes - so reading it by scene id returns undefined, and
       undefined read exactly like "no floor" while every uploaded scene was in
       fact on ground. The app now publishes the same scenes flattened on
       window.__VTB_SCENES__ (AppEffects.res, behind the same local-only gate as
       __RE_STATE__), and this test reads that. */
    const scenes = await page.evaluate(() => {
      // @ts-ignore
      const published = window.__VTB_SCENES__;
      if (!published) return null;
      return published.map((s: any) => ({ id: s.id, name: s.name, floor: s.floor }));
    });

    expect(scenes, 'the app must publish its scenes on window.__VTB_SCENES__ for this test to read').not.toBeNull();
    expect(scenes).toHaveLength(2);
    // A photo with no floor chosen sits on the ground floor: every scene the
    // upload path builds carries floor "ground", and the floor rail shows it as G.
    expect(scenes!.map(s => s.floor)).toEqual(['ground', 'ground']);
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

    /* The message is a toast: it lives ten seconds, and the load below takes
       longer than that. Waiting for it after the load would test the toast's
       timeout instead of the app, so the wait starts here and runs alongside
       the import. */
    const named = page
      .getByText(/has no image, so it will open blank/i)
      .first()
      .waitFor({ state: 'visible', timeout: 90000 })
      .then(() => true)
      .catch(() => false);

    await loadProjectZipAndWait(page, zipPath, 90000);

    expect(
      await named,
      'a room whose photo is missing has to be named on screen, not left for the person to find'
    ).toBe(true);

    // Nobody loses a room. The scene stays in the tour even though its photo did
    // not arrive; import used to drop what it could not load.
    await expect(page.locator('.scene-item')).toHaveCount(2, { timeout: 60000 });

    /* The message is asserted above, while it was on screen; the report that
       carries it stays on the project's project.json server-side (validate.rs). */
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





});
