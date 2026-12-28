import { expect, test } from '@playwright/test';
import path from 'node:path';
import { setupAIObservability } from './ai-helper';
import {
  clickStartBuildingIfVisible,
  imageUploadInput,
  resetClientState,
  setupAuthentication,
  waitForBuilderShellReady,
  waitForSidebarInteractive,
} from './e2e-helpers';

/* A row in the scene list is a room: one click goes there. This regressed once,
   when the "Needs a name" chip sat in the row and swallowed the click for a room
   that was not on screen yet, so the click opened the naming field instead of
   switching - and only on tours built from uploads, where rows are unnamed. */

/* Committed fixtures, so this runs on CI as well as on a workstation. */
const FIXTURES = path.resolve(process.cwd(), 'tests/e2e/fixtures/broker-panoramas');
const IMAGES = [
  path.join(FIXTURES, 'Interior_of_Hallwylska_360_degree_23_1024.jpg'),
  path.join(FIXTURES, 'Soissons_Cathedral_Interior_360x180__Picardy__France_-_Diliff_1024.jpg'),
];

const activeIndex = (page: any) =>
  page.evaluate(() => ((window as any).__RE_STATE__ ?? {}).activeIndex ?? -1);

test('one click on a row switches rooms on a tour built from uploads', async ({ page }) => {
  test.setTimeout(240000);
  await page.setViewportSize({ width: 1440, height: 900 });
  await setupAIObservability(page);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await waitForBuilderShellReady(page);
  await imageUploadInput(page).setInputFiles(IMAGES);
  await page.waitForTimeout(1200);
  await clickStartBuildingIfVisible(page);
  await waitForSidebarInteractive(page);
  await expect.poll(async () => page.locator('.scene-item').count(), { timeout: 120000 }).toBe(2);
  await page.waitForTimeout(1500);

  expect(await activeIndex(page)).toBe(0);
  await page.locator('.scene-item').nth(1).click();
  await expect.poll(async () => activeIndex(page), { timeout: 20000 }).toBe(1);

  await page.locator('.scene-item').nth(0).click();
  await expect.poll(async () => activeIndex(page), { timeout: 20000 }).toBe(0);
});

test('the Needs a name chip opens the naming field only for the room on screen', async ({ page }) => {
  test.setTimeout(240000);
  await page.setViewportSize({ width: 1440, height: 900 });
  await setupAIObservability(page);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await waitForBuilderShellReady(page);
  await imageUploadInput(page).setInputFiles(IMAGES);
  await page.waitForTimeout(1200);
  await clickStartBuildingIfVisible(page);
  await waitForSidebarInteractive(page);
  await expect.poll(async () => page.locator('.scene-item').count(), { timeout: 120000 }).toBe(2);
  await page.waitForTimeout(1500);

  const field = page.getByTestId('scene-room-name-input');

  // The active row's chip opens the field.
  await page.locator('.scene-item').nth(0).getByRole('button', { name: /Name the room for scene/i }).click();
  await expect(field).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(field).toBeHidden();

  // A row that is not on screen switches first; it does not open the field.
  await page.locator('.scene-item').nth(1).getByRole('button', { name: /Name the room for scene/i }).click();
  await expect.poll(async () => activeIndex(page), { timeout: 20000 }).toBe(1);
  expect(await field.count()).toBe(0);
});
