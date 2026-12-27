import { expect, test } from '@playwright/test';
import path from 'node:path';
import { setupAIObservability } from './ai-helper';
import {
  loadProjectZipAndWait,
  resetClientState,
  setupAuthentication,
  waitForBuilderShellReady,
} from './e2e-helpers';

const UNTAGGED_ONE = path.resolve(process.cwd(), 'tests/e2e/fixtures/untagged-one.vt.zip');

/* The new user's path: one panorama, no hotspots, no room name. Publish refuses
   it, and the refusal used to send people to a "# button on that scene" that
   does not exist. This drives the refusal and then the control that clears it. */
test('an untagged one-room tour is refused and then published past the gate', async ({ page }) => {
  test.setTimeout(240000);
  await setupAIObservability(page);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await page.goto('/builder');
  await waitForBuilderShellReady(page);
  await loadProjectZipAndWait(page, UNTAGGED_ONE);
  await page.waitForTimeout(2000);

  const rows = page.locator('.scene-item');
  expect(await rows.count()).toBe(1);
  const rowTitle = await rows.first().locator('h2').first().textContent();
  console.log('REFUSAL row title before naming:', JSON.stringify(rowTitle));

  // The refusal, in the dialog a person actually opens.
  await page.getByRole('button', { name: /^Publish/i }).first().click();
  await page.waitForTimeout(2500);
  const blocked = await page.locator('body').innerText();
  const roomLines = blocked.split('\n').filter(line => /room name/i.test(line));
  console.log('REFUSAL notice lines:', JSON.stringify(roomLines));
  await page.screenshot({ path: '/tmp/refusal-before.png' });
  expect(blocked).not.toContain('# button');
  expect(blocked).toContain('Name this room');
  await page.getByRole('button', { name: /^Cancel/i }).first().click();
  await page.waitForTimeout(800);

  // The control the message points at, on the row itself.
  await rows.first().getByRole('button', { name: /^Actions for / }).click();
  await page.getByRole('menuitem', { name: /Name this room/i }).click();
  const input = page.getByTestId('scene-room-name-input');
  await expect(input).toBeVisible();
  console.log('REFUSAL input opens with value:', JSON.stringify(await input.inputValue()));
  await page.screenshot({ path: '/tmp/refusal-input.png' });
  await input.fill('Living Room');
  await input.press('Enter');
  await page.waitForTimeout(1500);
  console.log('REFUSAL row title after naming:', JSON.stringify(await rows.first().locator('h2').first().textContent()));

  // Same dialog, no refusal left.
  await page.getByRole('button', { name: /^Publish/i }).first().click();
  await page.waitForTimeout(2500);
  const after = await page.locator('body').innerText();
  console.log('REFUSAL notice after naming:', JSON.stringify(after.split('\n').filter(line => /room name/i.test(line))));
  await page.screenshot({ path: '/tmp/refusal-after.png' });
  expect(after).not.toContain('no room name yet');
  expect(after).toContain('PUBLISH');
});
