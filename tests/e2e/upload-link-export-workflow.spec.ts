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
 * Three things this spec has to respect, all of them the app's own rules:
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
 * - The modal offers two packages (SidebarPublishOptionsContent): "Web Package"
 *   (4k and 2k profiles, on by default) writes web_only/, and "Standalone HTML"
 *   (desktop_blob_2k, off by default) writes desktop/. package_output.rs writes
 *   desktop/index.html only for the standalone profile, so a default publish has
 *   no desktop folder - and that is the default for a reason: the standalone
 *   package duplicates every image.
 */

async function readZipFrom(download: import('@playwright/test').Download) {
  expect(await download.failure()).toBeNull();
  const downloadPath = await download.path();
  if (!downloadPath || !fs.existsSync(downloadPath)) {
    throw new Error('Download path missing for export package');
  }
  return JSZip.loadAsync(fs.readFileSync(downloadPath));
}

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
    /* Click off-centre and press ENTER. Two traps, both of which made this
       spec wait forever on a product that works: a waypoint click does not
       open the Link Destination modal by itself (the hint bar says "Click to
       set waypoint, then ENTER to save hotspot button"), and a click on the
       exact viewer centre of a scene that already has a hotspot there opens
       that hotspot's popover with GO and MANUAL instead of placing a waypoint.
       Scene 1 of the fixture has its link at the centre, so centre is never
       free on it. */
    const viewer = page.locator('#viewer-stage');
    await expect(viewer).toBeVisible({ timeout: 30000 });
    const box = await viewer.boundingBox();
    if (!box) throw new Error('Viewer not found');
    /* Add Link first. A click on the stage only places a waypoint when the
       hotspot tool is armed; without it the click does nothing and the hint bar
       says nothing about ENTER or waypoints, which is exactly what this spec
       used to do before it waited 30 s for a modal that was never asked for. */
    await page.getByRole('button', { name: /Add Link/i }).click();
    await page.mouse.click(box.x + box.width * 0.35, box.y + box.height * 0.35);
    await page.waitForTimeout(1500);
    const hint = await page.locator('body').innerText().catch(() => '');
    console.log('UPLOAD_DIAG hint_has_enter=' + /ENTER/i.test(hint) + ' hint_has_waypoint=' + /waypoint/i.test(hint));
    await page.screenshot({ path: '/tmp/upload-after-click.png' }).catch(() => {});
    await page.keyboard.press('Enter');
    await page.waitForTimeout(2500);
    await page.screenshot({ path: '/tmp/upload-after-enter.png' }).catch(() => {});
    console.log('UPLOAD_DIAG modal_text_present=' + (await page.getByText('Link Destination').count()));

    await expect(page.getByText('Link Destination')).toBeVisible();
    await selectFirstLinkTarget(page);
    await page.getByRole('button', { name: 'Save Link' }).click();
    await expect(page.getByText('Link Destination')).toBeHidden();

    // 3. Publishing this tour is refused, and the refusal names the reason. This
    // is the guard that stops a broker shipping a tour with unnamed rooms.
    const publishBtn = page.getByLabel('Publish Tour');
    await expect(publishBtn).toBeEnabled({ timeout: 30000 });
    await publishBtn.click();
    // The gate disables Publish and says why in the dialog itself
    // (SidebarActionsSupport: disabled = roomsUnnamed), so the refusal is visible
    // before anyone clicks - it is not a toast after a click.
    const dialog = page.getByRole('dialog');
    await expect(dialog).toBeVisible({ timeout: 15000 });
    await expect(dialog.getByRole('button', { name: 'Publish', exact: true })).toBeDisabled({
      timeout: 30000,
    });
    await expect(dialog.getByText(/no room name yet/i)).toBeVisible({ timeout: 30000 });

    // The refusal dialog is modal: leaving it open makes the sidebar
    // non-interactive, and the next load then waits out its own timeout
    // ("Sidebar did not become interactive"). Close it first.
    await page.keyboard.press('Escape');
    await expect(dialog).toBeHidden({ timeout: 15000 });

    // 4. Export a tour that passes the same gate: the labelled fixture has room
    // names on both scenes and a link in each direction.
    await loadProjectZipAndWait(page, LABELLED_TOUR, 90000);
    await expect(page.locator('.scene-item')).toHaveCount(2, { timeout: 60000 });

    // 5. Put the first room on the first floor, so the package has something to
    // prove about floors. The floor rail is FloorNavigation; the id sits on the
    // wrapper span and the button is inside it.
    await page.locator('.scene-item').nth(0).click();
    await page.locator('#floor-nav-button-first button').click();
    await expect(page.locator('#floor-nav-button-first button')).toHaveClass(
      /viewer-control--active/,
      { timeout: 10000 },
    );

    // 6. Publish with the defaults: Web Package on, Standalone HTML off.
    const downloadPromise = page.waitForEvent('download', { timeout: 180000 });
    await page.getByLabel('Publish Tour').click();
    await expect(page.getByLabel(/Standalone HTML/i)).not.toBeChecked();
    await page.getByRole('button', { name: 'Publish', exact: true }).click();
    const download = await downloadPromise;

    expect(download.suggestedFilename()).toContain('.zip');

    // 7. What the default package ships: a root launcher, the web_only tree with
    // its libs and per-resolution folders, and image assets. The launcher is a
    // redirect into web_only, not a tour, so nothing is asserted about its body.
    const zip = await readZipFrom(download);
    expect(zip.file('index.html')).toBeTruthy();
    expect(zip.file('web_only/index.html')).toBeTruthy();
    expect(zip.file('web_only/libs/pannellum.js')).toBeTruthy();
    expect(zip.file('web_only/libs/pannellum.css')).toBeTruthy();

    const entries = Object.keys(zip.files);
    expect(entries.filter(name => /^web_only\/assets\/images\//.test(name)).length).toBeGreaterThan(0);

    // The standalone package is not part of a default publish; asking for it is a
    // separate test below, and it must not turn up uninvited.
    expect(zip.file('desktop/index.html')).toBeNull();
  });

  test('should include the standalone 2K package when it is asked for', async ({ page }) => {
    test.setTimeout(300000);

    await loadProjectZipAndWait(page, LABELLED_TOUR, 90000);
    await expect(page.locator('.scene-item')).toHaveCount(2, { timeout: 60000 });

    await page.locator('.scene-item').nth(0).click();
    await page.locator('#floor-nav-button-first button').click();

    const downloadPromise = page.waitForEvent('download', { timeout: 180000 });
    await page.getByLabel('Publish Tour').click();

    // "Standalone HTML" maps to the desktop_blob_2k profile, which is the only
    // thing that makes package_output.rs write desktop/index.html.
    //
    // Tick it and press Publish in the SAME dialog instance. The checkbox lives in
    // the dialog's own state (SidebarPublishOptionsContent), so closing and
    // reopening the dialog resets it to false; a version of this test that ticked
    // it, closed the dialog and reopened it would publish without the desktop build
    // and then assert against the wrong package. Do not tidy this into two steps.
    await page.getByLabel(/Standalone HTML/i).check();
    await page.getByRole('button', { name: 'Publish', exact: true }).click();
    const download = await downloadPromise;

    const zip = await readZipFrom(download);
    expect(zip.file('desktop/index.html')).toBeTruthy();
    // The web package is still selected, so both halves are in the one archive.
    expect(zip.file('web_only/index.html')).toBeTruthy();

    // The standalone tour carries the viewer UI it was built from. These are the
    // strings the templates write (TourTemplateHtmlSupportRender, TourScriptUIMap),
    // asserted as identifiers and JSON keys rather than formatted CSS or script
    // lines, so a minifier change does not break the test: the looking-mode
    // indicator with its L shortcut, the floor tag strip, and the floor the first
    // room was put on, in the embedded tour data.
    const desktopHtml = await zip.file('desktop/index.html')!.async('string');
    expect(desktopHtml).toContain('looking-mode-indicator');
    expect(desktopHtml).toContain('mode-shortcut-key');
    expect(desktopHtml).toContain('viewer-floor-tags-export');
    expect(desktopHtml).toContain('FLOOR_TAG_SHORTCUT_PAGE_SIZE');
    // The tour data is embedded as a JS object literal with template-string
    // values, so the floor reads floor:`first`, not "floor":"first".
    expect(desktopHtml).toMatch(/floor\s*:\s*[`"]first[`"]/);
  });
});
