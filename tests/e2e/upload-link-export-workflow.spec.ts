import { test, expect } from '@playwright/test';
import path from 'path';
import fs from 'fs';
import { fileURLToPath } from 'url';
import JSZip from 'jszip';
import { setupAIObservability } from './ai-helper';
import {
  createHotspotAtViewerCenter,
  loadProjectZipAndWait,
  resetClientState,
  selectFirstLinkTarget,
  uploadImageAndWaitForSceneCount,
  waitForNavigationStabilization,
  setupAuthentication,
} from './e2e-helpers';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const FIXTURES_DIR = path.join(__dirname, 'fixtures');
const IMAGE_PATH_1 = path.join(FIXTURES_DIR, 'image.jpg');
const IMAGE_PATH_2 = path.join(FIXTURES_DIR, 'image2.jpg');
const LABELLED_TOUR = path.join(FIXTURES_DIR, 'tour_linked.vt.zip');

/**
 * The broker's core loop: photos in, a link between rooms, a package out.
 *
 * Two things this spec has to respect, both of them the app's own rules:
 *
 * - The publish control is aria-label "Publish Tour" (SidebarActions), and it
 *   opens a "Publish Tour" modal whose confirm button is "Publish". There is no
 *   "Export Tour" label anywhere in the app, which is what this spec used to
 *   look for, so it could never pass.
 * - Publishing is refused until every scene has a room name and every scene but
 *   the last has an exit (ProjectConnectivity.validateTags/validateConnectivity).
 *   A freshly uploaded photo has no room name, so the tour built below is
 *   deliberately used to check that refusal, and the export is done on a fixture
 *   whose rooms are already named and linked.
 */
test.describe('Full Workflow: Upload -> Link -> Export', () => {
  test.beforeEach(async ({ page }) => {
    await setupAIObservability(page);
    await setupAuthentication(page, 'dev-token');
    await resetClientState(page, { authToken: 'dev-token' });
  });

  test('should complete full tour creation workflow', async ({ page }) => {
    test.setTimeout(300000); // 5 minutes

    // 1. Upload two scenes. Two, not three: a scene that is neither last nor
    // linked is a dead end, and the export gate refuses the tour.
    await uploadImageAndWaitForSceneCount(page, IMAGE_PATH_1, 1);
    await waitForNavigationStabilization(page);
    await uploadImageAndWaitForSceneCount(page, IMAGE_PATH_2, 2);
    await waitForNavigationStabilization(page);

    // 2. Link scene 1 -> scene 2
    await page.locator('.scene-item').nth(0).click();
    await waitForNavigationStabilization(page);
    await createHotspotAtViewerCenter(page);

    await expect(page.getByText('Link Destination')).toBeVisible();
    await selectFirstLinkTarget(page);
    await page.getByRole('button', { name: 'Save Link' }).click();
    await expect(page.getByText('Link Destination')).toBeHidden();

    // 3. Publishing this tour is refused, and the refusal names the reason. This
    // is the guard that stops a broker shipping a tour with unnamed rooms.
    const publishBtn = page.getByLabel('Publish Tour');
    await expect(publishBtn).toBeEnabled({ timeout: 30000 });
    await publishBtn.click();
    await page.getByRole('button', { name: 'Publish', exact: true }).click();
    await expect(page.getByText(/no room name yet/i)).toBeVisible({ timeout: 60000 });

    // 4. Export a tour that passes the same gate: the labelled fixture has room
    // names on both scenes and a link in each direction.
    await loadProjectZipAndWait(page, LABELLED_TOUR, 90000);
    await expect(page.locator('.scene-item')).toHaveCount(2, { timeout: 60000 });

    // 4b. Put the first room on the first floor before publishing, so the package
    // has something to prove about floors. The floor rail is FloorNavigation; the
    // id sits on the wrapper span and the button is inside it.
    await page.locator('.scene-item').nth(0).click();
    await page.locator('#floor-nav-button-first button').click();
    await expect(page.locator('#floor-nav-button-first button')).toHaveClass(
      /viewer-control--active/,
      { timeout: 10000 },
    );

    const downloadPromise = page.waitForEvent('download', { timeout: 180000 });
    await page.getByLabel('Publish Tour').click();
    await page.getByRole('button', { name: 'Publish', exact: true }).click();
    const download = await downloadPromise;

    expect(download.suggestedFilename()).toContain('.zip');
    expect(await download.failure()).toBeNull();

    const downloadPath = await download.path();
    if (!downloadPath || !fs.existsSync(downloadPath)) {
      throw new Error('Download path missing for export package');
    }

    // The package layout is desktop/, web_only/ and the two touch variants
    // (backend/src/services/project/package_output.rs). The old assertion looked
    // for standalone/tour_hd/, which the exporter has never written.
    const zipBytes = fs.readFileSync(downloadPath);
    const zip = await JSZip.loadAsync(zipBytes);
    expect(zip.file('desktop/index.html')).toBeTruthy();
    expect(zip.file('web_only/index.html')).toBeTruthy();

    // The exported tour carries the viewer UI it was built from. These are the
    // strings the templates write (TourTemplateHtmlSupportRender, TourScriptUIMap),
    // asserted as identifiers and JSON keys rather than formatted CSS or script
    // lines, so a minifier change does not break the test:
    // - the looking-mode indicator and its L shortcut, which is the keyboard
    //   shortcut an exported tour documents,
    // - the floor tag strip the export shows when a tour has floors,
    // - the floor the first room was put on, in the embedded tour data.
    const desktopHtml = await zip.file('desktop/index.html')!.async('string');
    expect(desktopHtml).toContain('looking-mode-indicator');
    expect(desktopHtml).toContain('mode-shortcut-key');
    expect(desktopHtml).toContain('viewer-floor-tags-export');
    expect(desktopHtml).toContain('FLOOR_TAG_SHORTCUT_PAGE_SIZE');
    expect(desktopHtml).toMatch(/"floor"\s*:\s*"first"/);
  });
});
