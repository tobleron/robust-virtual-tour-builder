import { test, expect, type Page } from '@playwright/test';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import {
  resetClientState,
  sceneItem,
  setupAuthentication,
  uploadImageAndWaitForSceneCount,
  waitForBuilderShellReady,
} from './e2e-helpers';

// Builds the public demo tour in the patched builder and keeps the exported
// standalone HTML. The scenes are three public Poly Haven panoramas; the tour is
// corridor -> kitchen -> corridor -> living room, so the route returns to the
// starting scene before it ends.
const SCENES_DIR = path.resolve(process.cwd(), 'tests/e2e/fixtures/demo-scenes');
const OUT_DIR = path.resolve(process.cwd(), 'demo-export');

async function selectScene(page: Page, index: number) {
  await sceneItem(page, index).click();
  await page.waitForTimeout(1200);
}

async function createLink(page: Page, fromIndex: number, toSceneName: RegExp, x: number, y: number) {
  await selectScene(page, fromIndex);
  const stage = page.locator('#viewer-stage');
  await expect(stage).toBeVisible({ timeout: 30000 });
  const box = await stage.boundingBox();
  if (!box) throw new Error('Viewer not found');

  await page.keyboard.down('Alt');
  await page.mouse.click(box.x + box.width * x, box.y + box.height * y);
  await page.keyboard.up('Alt');

  const dialog = page.locator('[role="dialog"]');
  await expect(dialog).toBeVisible({ timeout: 15000 });
  const select = dialog.locator('select').first();
  await expect(select).toBeVisible({ timeout: 10000 });

  const options = select.locator('option');
  const count = await options.count();
  let chosen: string | null = null;
  for (let i = 0; i < count; i += 1) {
    const option = options.nth(i);
    const text = (await option.textContent()) ?? '';
    if (toSceneName.test(text)) {
      chosen = await option.getAttribute('value');
      break;
    }
  }
  if (!chosen) {
    const texts = await options.allTextContents();
    throw new Error(`No link target matched ${toSceneName} in [${texts.join(', ')}]`);
  }
  await select.selectOption(chosen);
  const saveLink = dialog.getByRole('button', { name: /Save Link/i });
  await saveLink.click();
  await expect(dialog).not.toBeVisible({ timeout: 15000 });
  await page.waitForTimeout(1200);
}

test('demo tour exports as one standalone file', async ({ page }) => {
  test.setTimeout(1800000);
  fs.mkdirSync(OUT_DIR, { recursive: true });

  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await waitForBuilderShellReady(page);

  // Upload order decides scene order, and the tour starts at the first scene.
  const uploads: Array<[string, number]> = [
    ['corridor.webp', 1],
    ['kitchen.webp', 2],
    ['living_room.webp', 3],
  ];
  for (const [file, expected] of uploads) {
    await uploadImageAndWaitForSceneCount(page, path.join(SCENES_DIR, file), expected, 480000);
  }
  await expect
    .poll(async () => (await page.locator('#sidebar-scenes [data-scene-id], .scene-item').count()), {
      timeout: 60000,
    })
    .toBeGreaterThanOrEqual(3);

  // Corridor -> Kitchen, Kitchen -> Corridor, Corridor -> Living Room. The two
  // corridor hotspots are placed far apart so each is reachable on its own.
  await createLink(page, 0, /kitchen/i, 0.3, 0.55);
  await createLink(page, 1, /corridor/i, 0.5, 0.5);
  await createLink(page, 0, /living/i, 0.72, 0.42);

  await selectScene(page, 0);
  const corridorHotspots = await page.locator('.hs-hotspot-control--center').count();
  expect(corridorHotspots).toBe(2);
  await selectScene(page, 1);
  expect(await page.locator('.hs-hotspot-control--center').count()).toBe(1);

  const publish = page.getByRole('button', { name: 'Publish Tour' });
  await expect(publish).toBeEnabled({ timeout: 90000 });
  await publish.click();

  const dialog = page.getByRole('dialog');
  const standaloneLabel = dialog.locator('label', { hasText: 'Standalone HTML' });
  if (await standaloneLabel.count()) {
    const checkbox = standaloneLabel.locator('input[type="checkbox"]').first();
    if ((await checkbox.count()) && !(await checkbox.isChecked())) await checkbox.check();
  }

  const downloadPromise = page.waitForEvent('download', { timeout: 420000 });
  await dialog.getByRole('button', { name: 'Publish', exact: true }).click();
  const download = await downloadPromise;
  expect(await download.failure()).toBeNull();

  const zipPath = path.join(OUT_DIR, 'export.zip');
  await download.saveAs(zipPath);
  execFileSync('unzip', ['-o', '-q', zipPath, 'desktop/index.html', '-d', OUT_DIR]);
  const desktopHtml = path.join(OUT_DIR, 'desktop/index.html');
  const html = fs.readFileSync(desktopHtml, 'utf8');

  expect(html).not.toContain('href="./libs/pannellum.css"');
  expect(html).not.toContain('src="./libs/pannellum.js"');
  expect(html.toLowerCase()).toContain('mit license');
  fs.copyFileSync(desktopHtml, path.join(OUT_DIR, 'tour-demo.html'));
});
