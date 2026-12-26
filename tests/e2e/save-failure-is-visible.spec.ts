import { test, expect } from '@playwright/test';
import path from 'path';
import { setupAIObservability } from './ai-helper';
import { loadProjectZipAndWait, resetClientState, setupAuthentication, waitForBuilderShellReady } from './e2e-helpers';

const LINKED_ZIP = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_linked.vt.zip');

/**
 * A save that fails has to say so. Before this, three 500s on the snapshot sync
 * left the screen silent for the whole retry window - twenty-four seconds in
 * the verifier's run - and a person closing the tab believed their tour was
 * stored.
 */
test('a failing save says so immediately, and a retry can succeed', async ({ page }) => {
  test.setTimeout(300000);
  await setupAIObservability(page);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await waitForBuilderShellReady(page);
  await loadProjectZipAndWait(page, LINKED_ZIP, 90000);
  await page.waitForTimeout(2000);

  const badge = page.getByTestId('save-status');
  await expect(badge).toBeVisible({ timeout: 15000 });

  // Every snapshot sync fails for now.
  let failing = true;
  await page.route(
    url => url.pathname.includes('/api/project/snapshot'),
    route =>
      failing
        ? route.fulfill({ status: 500, contentType: 'application/json', body: '{"error":"injected"}' })
        : route.continue()
  );

  // An edit: this is what a person does before they close the tab.
  const nameInput = page.locator('#project-name-input');
  await nameInput.fill('Saved Or Not');
  await nameInput.blur();

  // Within a couple of seconds the app must stop claiming the work is saved.
  await expect(badge).not.toHaveText('All changes saved', { timeout: 5000 });
  await expect(badge).toContainText(/Unsaved changes|Not saved/, { timeout: 5000 });

  // And once the failure is known, a retry is offered.
  await expect(page.getByTestId('save-status-retry')).toBeVisible({ timeout: 45000 });

  // Let the endpoint recover and retry from the notice.
  failing = false;
  await page.getByTestId('save-status-retry').click();
  await expect(badge).toHaveText('All changes saved', { timeout: 30000 });
});
