import { expect, test } from '@playwright/test';
import path from 'node:path';
import { setupAIObservability } from './ai-helper';
import { loadProjectZipAndWait, resetClientState, setupAuthentication, waitForBuilderShellReady } from './e2e-helpers';

const UNTAGGED_ONE = path.resolve(process.cwd(), 'tests/e2e/fixtures/untagged-one.vt.zip');

/* A blocked export has to be readable. The toast used to say "Export blocked"
   and then repeat it as the sentence underneath, and its right edge ran off the
   window, which is where the words that name what is missing live. */
test('the export-blocked toast says it once and fits the window', async ({ page }) => {
  test.setTimeout(200000);
  await page.setViewportSize({ width: 1100, height: 720 });
  await setupAIObservability(page);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await page.goto('/builder');
  await waitForBuilderShellReady(page);
  await loadProjectZipAndWait(page, UNTAGGED_ONE);
  await page.waitForTimeout(2000);

  await page.getByRole('button', { name: /^Publish/i }).first().click();
  await page.waitForTimeout(2000);
  await page.getByRole('button', { name: /^PUBLISH$/i }).first().click().catch(() => {});
  await page.waitForTimeout(2500);

  const toast = page.locator('.viewer-toast').first();
  await expect(toast).toBeVisible();
  const text = (await toast.innerText()).replace(/\s+/g, ' ');
  console.log('TOAST text:', JSON.stringify(text));

  // Said once: the headline carries "Export blocked", the sentence explains it.
  const repeats = text.split('Export blocked').length - 1;
  expect(repeats).toBe(1);
  expect(text).toContain('room name');

  const box = await toast.boundingBox();
  const viewportWidth = await page.evaluate(() => window.innerWidth);
  console.log('TOAST box:', JSON.stringify(box), 'viewport:', viewportWidth);
  expect(box).not.toBeNull();
  expect((box?.x ?? 0) + (box?.width ?? 0)).toBeLessThanOrEqual(viewportWidth);
  expect(box?.x ?? 0).toBeGreaterThanOrEqual(0);
});
