import { expect, test } from '@playwright/test';
import path from 'node:path';
import { setupAIObservability } from './ai-helper';
import { loadProjectZipAndWait, resetClientState, setupAuthentication, waitForBuilderShellReady } from './e2e-helpers';

const UNTAGGED_ONE = path.resolve(process.cwd(), 'tests/e2e/fixtures/untagged-one.vt.zip');

/* The publish gate has to be readable. It used to be a red toast that said
   "Export blocked" twice and ran off the right edge of the window; the app now
   stops the export at the button - Publish is disabled while a room has no name
   - so this test describes that, and checks the person can see which room is
   the one holding the tour. Measured on this build: both Publish buttons
   disabled, the room's name field reading "unlabeled", no toast at all. */
test('the publish gate stops an export with an unnamed room and says which room', async ({ page }) => {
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

  /* The refusal lives on the control, not in a toast: the person sees that
     Publish cannot be pressed instead of pressing it and being told no. */
  const confirm = page.getByRole('button', { name: /^Publish$/i }).first();
  await expect(confirm).toBeVisible();
  await expect(confirm).toBeDisabled();

  // And the room that needs the name is the one the sidebar is showing as unnamed.
  await expect(page.locator('.viewer-persistent-label-name').first()).toHaveText(/unlabeled/i);

  // Nothing claims an export failed: nothing was attempted.
  await expect(page.locator('.viewer-toast', { hasText: /Export blocked/i })).toHaveCount(0);
});
