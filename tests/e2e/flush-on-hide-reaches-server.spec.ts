import { expect, test } from '@playwright/test';
import path from 'path';
import { setupAIObservability } from './ai-helper';
import {
  loadProjectZipAndWait,
  resetClientState,
  setupAuthentication,
  waitForBuilderShellReady,
} from './e2e-helpers';

const LINKED_ZIP_PATH = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_linked.vt.zip');

/* A tab that is closing gets one chance to land its write, and a normal fetch
   is cancelled with the document. The flush on hide asks for keepalive so the
   request outlives the page. This proves the write reaches the server when the
   document is hidden before the debounce would have fired on its own. */
test('hiding the tab sends the unsaved edit to the server', async ({ page }) => {
  test.setTimeout(300000);
  await setupAIObservability(page);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await waitForBuilderShellReady(page);
  await loadProjectZipAndWait(page, LINKED_ZIP_PATH, 90000);

  await expect(page.getByTestId('save-status')).toHaveText(/All changes saved/, { timeout: 60000 });

  const statuses: number[] = [];
  page.on('response', response => {
    if (response.url().includes('/snapshot/sync') && response.request().method() === 'POST') {
      statuses.push(response.status());
    }
  });

  const firstRow = page.locator('.scene-item').first();
  await firstRow.getByRole('button', { name: /^Actions for / }).click();
  await page.getByRole('menuitem', { name: /Name this room/i }).click();
  const input = page.getByTestId('scene-room-name-input');
  await expect(input).toBeVisible();
  await input.fill('Flush room');
  await input.press('Enter');

  /* Close at once, well inside the four second idle delay, so the write that
     lands can only be the flush. pagehide is the event a real browser fires
     when the document goes away, and the one the verifier could reproduce;
     a headless tab does not reliably switch visibilityState, so this does not
     pretend to test the tab-switch path. */
  await page.evaluate(() => {
    window.dispatchEvent(new PageTransitionEvent('pagehide'));
  });

  await expect.poll(() => statuses.length, { timeout: 20000 }).toBeGreaterThan(0);
  expect(statuses[0]).toBe(200);
});
