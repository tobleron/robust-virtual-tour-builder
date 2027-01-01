import { test, expect } from '@playwright/test';
import path from 'path';
import { setupAIObservability } from './ai-helper';
import { loadProjectZipAndWait, resetClientState, setupAuthentication, waitForBuilderShellReady } from './e2e-helpers';

/* An ordinary two-room tour exports.
 *
 * The refusal for two rooms that would resolve to one image name is asserted at
 * the check itself (tests/unit/ExporterDuplicateImageNames_v.test.res). Room
 * names are derived from "<sequence>_<label>.webp" as a tour loads, so the normal
 * flow cannot build that collision, and a browser spec that constructed one by
 * hand was testing a door the product does not have - it went red the moment
 * importing started normalising names.
 *
 * This is the other side of it: the guard must not fire on a normal tour. A
 * refusal shows up as a toast and no upload at all, so the upload is the proof.
 */
const LINKED_ZIP = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_linked.vt.zip');

test('two rooms with their own names export', async ({ page }) => {
  test.setTimeout(240000);
  await setupAIObservability(page);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await waitForBuilderShellReady(page);

  const packageRequests: string[] = [];
  page.on('request', request => {
    if (request.method() === 'POST' && new URL(request.url()).pathname.includes('create-tour-package')) {
      packageRequests.push(request.url());
    }
  });

  await loadProjectZipAndWait(page, LINKED_ZIP, 90000);
  await page.waitForTimeout(1500);

  const publish = page.getByRole('button', { name: 'Publish Tour' });
  await expect(publish).toBeEnabled({ timeout: 30000 });
  await publish.click();
  const confirm = page.getByRole('dialog').getByRole('button', { name: 'Publish', exact: true });
  if (await confirm.isVisible({ timeout: 10000 }).catch(() => false)) await confirm.click();

  /* 120s: two rooms and one image on a shared runner. The point is that the
     upload is sent at all, not how fast. */
  await expect
    .poll(() => packageRequests.length, { timeout: 120000 })
    .toBeGreaterThan(0);
});
