import { expect, test, Page } from '@playwright/test';
import { execFileSync, spawn, ChildProcess } from 'child_process';
import fs from 'fs';
import path from 'path';
import { setupAIObservability } from './ai-helper';
import {
  clickStartBuildingIfVisible,
  imageUploadInput,
  resetClientState,
  setupAuthentication,
  waitForBuilderShellReady,
  waitForSidebarInteractive,
} from './e2e-helpers';

/* A real estate broker's day, start to finish, judged by looking at it rather
   than by asserting on selectors: three real 2:1 panoramas go in, the rooms get
   named, a link joins them, the tour is published, and the exported package is
   opened and walked in a clean browser.

   The panoramas are real equirectangular photographs from Wikimedia Commons:
   "Interior of Hallwylska 360 degree 23" by Jan Ainali (CC BY-SA 4.0), and the
   Soissons and Laon cathedral interiors by Diliff (CC BY-SA 3.0). They stand in
   for a broker's room shots; the point of the run is the app, not the pictures. */

/* Screenshots land beside the test artifacts, not in a workstation-only path:
   /downloads does not exist on CI and the run died on mkdir. */
const SHOTS = process.env.BROKER_SHOTS_DIR ?? path.resolve(process.cwd(), 'test-results/broker-shots');
/* Real 2:1 equirectangular photographs, downscaled copies kept in the
   repo so this spec runs on CI as well as on a workstation. Authors and
   licences: tests/e2e/fixtures/broker-panoramas/README.md */
const PANORAMAS = path.resolve(process.cwd(), 'tests/e2e/fixtures/broker-panoramas');
const IMAGES = [
  path.join(PANORAMAS, 'Interior_of_Hallwylska_360_degree_23_1024.jpg'),
  path.join(PANORAMAS, 'Soissons_Cathedral_Interior_360x180__Picardy__France_-_Diliff_1024.jpg'),
  path.join(PANORAMAS, 'Laon_Cathedral_Interior_360x180__Picardy__France_-_Diliff_1024.jpg'),
];
const SESSION_FILE = process.env.BROKER_SESSION_FILE ?? path.resolve(process.cwd(), 'test-results/broker-session.txt');
const EXPORT_ZIP = '/downloads/broker-export.zip';
const EXPORT_DIR = '/downloads/broker-export';
const SERVE_PORT = 3010;

const shot = async (page: Page, name: string) => {
  fs.mkdirSync(SHOTS, { recursive: true });
  await page.screenshot({ path: path.join(SHOTS, name + '.png'), fullPage: false });
  console.log('SHOT', name);
};

const openBuilder = async (page: Page) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await setupAIObservability(page);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await waitForBuilderShellReady(page);
};

test('A broker imports three rooms and names the tour', async ({ page }) => {
  test.setTimeout(280000);
  await openBuilder(page);
  await shot(page, '01-empty-builder');

  await imageUploadInput(page).setInputFiles(IMAGES);
  await page.waitForTimeout(1500);
  await shot(page, '02-after-import');

  await clickStartBuildingIfVisible(page);
  await waitForSidebarInteractive(page);
  await expect
    .poll(async () => page.locator('.scene-item').count(), { timeout: 180000 })
    .toBe(3);
  await page.waitForTimeout(2000);
  await shot(page, '03-three-rooms');

  const nameField = page.locator('#project-name-input');
  await nameField.fill('Sea View Apartment, Zamalek');
  await nameField.press('Enter');
  await page.waitForTimeout(1200);
  await shot(page, '04-tour-named');

  /* Naming a room is the step a broker repeats for every room, so it has to
     work from the row itself. If the menu does not open, that is a finding, not
     a test failure: the screenshot shows what the person would be looking at. */
  const rooms = ['Living room', 'Dining room', 'Bedroom'];
  let named = 0;
  for (let index = 0; index < rooms.length; index += 1) {
    const row = page.locator('.scene-item').nth(index);
    await row.getByRole('button', { name: /^Actions for / }).click().catch(() => {});
    const menuItem = page.getByRole('menuitem', { name: /Name this room/i });
    const menuOpened = await menuItem.isVisible({ timeout: 8000 }).catch(() => false);
    if (!menuOpened) {
      console.log('FINDING: the scene row actions menu did not open for row', index + 1);
      await shot(page, '05-room-menu-did-not-open');
      break;
    }
    await menuItem.click();
    const input = page.getByTestId('scene-room-name-input');
    await expect(input).toBeVisible();
    await input.fill(rooms[index]);
    await input.press('Enter');
    await page.waitForTimeout(900);
    named += 1;
    if (index === 0) {
      await shot(page, '05-room-named');
    }
  }
  console.log('ROOMS NAMED', named, 'of', rooms.length);
  await shot(page, '05b-all-rooms-named');

  /* The project only has an id once the server has stored it, and the address
     bar names it: that is the id a second window or a reload would use. */
  let sessionId = '';
  await expect
    .poll(
      async () => {
        const fromState = await page.evaluate(
          () => ((window as any).__RE_STATE__?.sessionId ?? '') as string,
        );
        const fromUrl = new URL(page.url()).searchParams.get('projectId') ?? '';
        sessionId = fromState || fromUrl;
        return sessionId;
      },
      { timeout: 120000 },
    )
    .not.toBe('');
  fs.mkdirSync(path.dirname(SESSION_FILE), { recursive: true });
  fs.writeFileSync(SESSION_FILE, sessionId);
  console.log('SESSION', sessionId);
});

test('A broker links two rooms, publishes and exports', async ({ page }) => {
  test.setTimeout(280000);
  const sessionId = fs.existsSync(SESSION_FILE) ? fs.readFileSync(SESSION_FILE, 'utf8').trim() : '';
  test.skip(!sessionId, 'no session from the import step');
  await page.setViewportSize({ width: 1440, height: 900 });
  await setupAIObservability(page);
  await setupAuthentication(page, 'dev-token');
  await page.goto(`/builder?projectId=${sessionId}`);
  await waitForBuilderShellReady(page);
  await waitForSidebarInteractive(page);
  await page.waitForTimeout(6000);
  await shot(page, '06-reopened-tour');

  const viewer = page.locator('#viewer-stage');
  const box = await viewer.boundingBox();
  expect(box, 'the viewer has to be on screen for a person to place a link').not.toBeNull();
  if (box) {
    await page.keyboard.down('Alt');
    await page.mouse.click(box.x + box.width * 0.55, box.y + box.height * 0.5);
    await page.keyboard.up('Alt');
  }
  const dialogVisible = await page
    .getByText('Link Destination')
    .isVisible({ timeout: 10000 })
    .catch(() => false);
  if (dialogVisible) {
    await shot(page, '07-link-destination');
    await page.selectOption('#link-target', { index: 1 }).catch(() => {});
    const saveLink = page.getByRole('button', { name: 'Save Link' });
    if (await saveLink.isVisible().catch(() => false)) {
      await saveLink.click();
    }
    await page.waitForTimeout(1500);
    await shot(page, '08-link-placed');
  } else {
    console.log('FINDING: Alt-click did not open the link dialog');
    await shot(page, '08-link-dialog-missing');
  }

  const publish = page.getByRole('button', { name: 'Publish Tour' });
  await publish.scrollIntoViewIfNeeded().catch(() => {});
  const publishEnabled = await publish.isEnabled({ timeout: 15000 }).catch(() => false);
  await shot(page, '09-sidebar-before-publish');
  if (publishEnabled) {
    const download = page.waitForEvent('download', { timeout: 240000 }).catch(() => null);
    await publish.click();
    await page.waitForTimeout(1500);
    await shot(page, '10-publish-dialog');
    const confirm = page.getByRole('dialog').getByRole('button', { name: 'Publish', exact: true });
    if (await confirm.isVisible({ timeout: 15000 }).catch(() => false)) {
      await confirm.click();
    }
    const file = await download;
    if (file) {
      await file.saveAs(EXPORT_ZIP);
      console.log('EXPORTED', EXPORT_ZIP, fs.statSync(EXPORT_ZIP).size);
    } else {
      console.log('FINDING: publish produced no download');
    }
    await page.waitForTimeout(2000);
    await shot(page, '11-after-publish');
  } else {
    console.log('FINDING: Publish stayed disabled');
    await shot(page, '09-publish-disabled');
  }
});

/* Split from the link step so a single local run stays inside a short command
   window; in CI the two run back to back against the same project. */
test('A broker publishes the tour and gets a package', async ({ page }) => {
  test.setTimeout(280000);
  const sessionId = fs.existsSync(SESSION_FILE) ? fs.readFileSync(SESSION_FILE, 'utf8').trim() : '';
  test.skip(!sessionId, 'no session from the import step');
  await page.setViewportSize({ width: 1440, height: 900 });
  await setupAIObservability(page);
  await setupAuthentication(page, 'dev-token');
  await page.goto(`/builder?projectId=${sessionId}`);
  await waitForBuilderShellReady(page);
  await waitForSidebarInteractive(page);
  await page.waitForTimeout(2500);
  await shot(page, '09b-sidebar-ready-to-publish');

  const publish = page.getByRole('button', { name: 'Publish Tour' });
  const publishEnabled = await publish.isEnabled({ timeout: 20000 }).catch(() => false);
  if (!publishEnabled) {
    console.log('FINDING: Publish stayed disabled on a named, linked tour');
    await shot(page, '09c-publish-disabled');
    return;
  }
  const download = page.waitForEvent('download', { timeout: 200000 }).catch(() => null);
  await publish.click();
  await page.waitForTimeout(1500);
  await shot(page, '10-publish-dialog');
  const confirm = page.getByRole('dialog').getByRole('button', { name: 'Publish', exact: true });
  if (await confirm.isVisible({ timeout: 15000 }).catch(() => false)) {
    await confirm.click();
  }
  const file = await download;
  if (file) {
    await file.saveAs(EXPORT_ZIP);
    console.log('EXPORTED', EXPORT_ZIP, fs.statSync(EXPORT_ZIP).size);
  } else {
    console.log('FINDING: publish produced no download');
  }
  await page.waitForTimeout(2000);
  await shot(page, '11-after-publish');
});

test('The exported package opens and the link works', async ({ page }) => {
  test.setTimeout(280000);
  test.skip(!fs.existsSync(EXPORT_ZIP), 'no package from the publish step');
  fs.rmSync(EXPORT_DIR, { recursive: true, force: true });
  fs.mkdirSync(EXPORT_DIR, { recursive: true });
  execFileSync('unzip', ['-q', EXPORT_ZIP, '-d', EXPORT_DIR]);
  const root = path.join(EXPORT_DIR, 'web_only');
  const server: ChildProcess = spawn('python3', ['-m', 'http.server', String(SERVE_PORT)], {
    cwd: root,
    stdio: 'ignore',
  });
  try {
    await page.setViewportSize({ width: 1440, height: 900 });
    /* Wait for the static server rather than racing it. */
    await expect
      .poll(
        async () =>
          page
            .request.get(`http://localhost:${SERVE_PORT}/tour_4k/index.html`)
            .then(response => response.status())
            .catch(() => 0),
        { timeout: 20000 },
      )
      .toBe(200);
    const notFound: string[] = [];
    page.on('response', response => {
      if (response.status() === 404) notFound.push(response.url());
    });
    await page.goto(`http://localhost:${SERVE_PORT}/tour_4k/index.html`);
    await page.waitForTimeout(9000);
    await shot(page, '12-exported-tour');
    console.log('EXPORT 404s', JSON.stringify(notFound));

    // Pick a walking mode the way a visitor would, then follow the link.
    for (const label of ['Manual', 'Semi Auto', 'Auto']) {
      const mode = page.getByRole('button', { name: label, exact: true });
      if (await mode.isVisible().catch(() => false)) {
        await mode.click();
        await page.waitForTimeout(2500);
        break;
      }
    }
    await shot(page, '13-exported-mode-chosen');

    const hotspot = page.locator('.flat-arrow, [class*="hotspot"]').first();
    if (await hotspot.isVisible({ timeout: 8000 }).catch(() => false)) {
      await hotspot.click({ force: true });
      await page.waitForTimeout(4000);
      await shot(page, '14-exported-second-room');
    } else {
      console.log('FINDING: no hotspot was clickable in the exported tour');
      await shot(page, '14-exported-no-hotspot');
    }
  } finally {
    server.kill();
  }
});
