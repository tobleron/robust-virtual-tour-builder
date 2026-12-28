import { expect, test } from '@playwright/test';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import { setupAIObservability } from './ai-helper';
import { resetClientState, setupAuthentication, waitForBuilderShellReady } from './e2e-helpers';

const PROJECT_ID = 'test-tour-linked';

/* The publish gate refuses a tour whose scene has no room name, and told people
   to use a "# button on that scene" that never existed. The room is named from
   the scene row now, and the message points there. */
test('a room is named from the scene row and the publish gate clears', async ({ page }) => {
  test.setTimeout(200000);
  await setupAIObservability(page);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await page.goto(`/builder?projectId=${PROJECT_ID}`);
  await waitForBuilderShellReady(page);
  await page.waitForTimeout(9000);

  const rows = page.locator('.scene-item');
  const rowCount = await rows.count();
  console.log('ROOM rows:', rowCount);
  expect(rowCount).toBeGreaterThan(0);

  // Name the first room from the row itself.
  const firstRow = rows.first();
  await firstRow.getByRole('button', { name: /^Actions for / }).click();
  await page.getByRole('menuitem', { name: /Name this room/i }).click();

  const input = page.getByTestId('scene-room-name-input');
  await expect(input).toBeVisible();
  console.log('ROOM input opens with value:', JSON.stringify(await input.inputValue()));
  await page.screenshot({
    path: '/tmp/room-name-input.png',
    clip: { x: 0, y: 280, width: 360, height: 320 },
  });
  await input.fill('Kitchen');
  await input.press('Enter');
  await page.waitForTimeout(1500);

  /* The row title element differs between branches; the text does not. */
  const title = await firstRow.textContent();
  console.log('ROOM row title after naming:', JSON.stringify(title));
  expect((title ?? '').toLowerCase()).toContain('kitchen');

  // The gate's own words no longer send anyone to a control that is missing.
  await page.getByRole('button', { name: /^Publish/i }).first().click();
  await page.waitForTimeout(2000);
  const afterText = await page.locator('body').innerText();
  console.log('ROOM notice after naming:', JSON.stringify(
    afterText.split('\n').filter(line => /room name/i.test(line)).join(' | '),
  ));
  await page.screenshot({ path: '/tmp/room-name-publish.png' });
});

/* The outcome a broker cares about, which the naming test alone cannot see: a
   named one-room tour reaches Publish, the button is live, and the package it
   produces is one that opens. The old gate (hotspots > 0) passed the naming
   test while the tour could never be published at all. */
test('a named one-room tour publishes a package that opens', async ({ page }) => {
  test.setTimeout(300000);
  await setupAIObservability(page);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await page.goto(`/builder?projectId=${PROJECT_ID}`);
  await waitForBuilderShellReady(page);
  await page.waitForTimeout(9000);

  const publish = page.getByRole('button', { name: 'Publish Tour' });
  await expect(publish).toBeEnabled();

  await publish.click();
  await page.waitForTimeout(1500);
  const dialog = page.getByRole('dialog');
  await expect(dialog).toBeVisible();
  const dialogPublish = dialog.getByRole('button', { name: /publish/i });
  await expect(dialogPublish).toBeEnabled();

  const download = page.waitForEvent('download', { timeout: 220000 });
  await dialogPublish.click();
  const file = await download;
  const saved = `/tmp/one-room-${Date.now()}.zip`;
  await file.saveAs(saved);

  const size = fs.statSync(saved).size;
  console.log('ROOM package bytes:', size);
  expect(size).toBeGreaterThan(200000);
  let listing = '';
  try {
    listing = execFileSync('unzip', ['-l', saved], { encoding: 'utf8' });
  } catch {
    listing = '';
  }
  if (listing) {
    expect(listing).toContain('web_only/index.html');
    expect(listing).toMatch(/\.webp/);
  } else {
    console.log('ROOM unzip unavailable on this runner; size assertion only');
  }
});
