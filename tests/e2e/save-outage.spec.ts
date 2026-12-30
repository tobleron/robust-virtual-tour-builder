import { test, expect, Page } from '@playwright/test';
import path from 'path';
import { setupAIObservability } from './ai-helper';
import { dumpSaveDiagnostics, loadProjectZipAndWait, resetClientState, setupAuthentication, waitForBuilderShellReady } from './e2e-helpers';

const LINKED_ZIP = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_linked.vt.zip');

/** Open a saved project, wait for its first sync, and let a caller break the sync endpoint. */
async function openSavedProject(page: Page) {
  await setupAIObservability(page);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await waitForBuilderShellReady(page);
  await loadProjectZipAndWait(page, LINKED_ZIP, 90000);
  // The boot sync has to land: the draft comparison is against this device's
  // last successful sync, and without one there is nothing to compare.
  await expect(page.getByTestId('save-status')).toHaveText('All changes saved', { timeout: 30000 });
}

function failSyncUntilCleared(page: Page) {
  const state = { failing: true, served: 0 };
  page.route(url => url.pathname.includes('/api/project/snapshot'), async route => {
    if (state.failing) {
      state.served += 1;
      await route.fulfill({ status: 500, contentType: 'application/json', body: '{"error":"injected"}' });
    } else {
      await route.continue();
    }
  });
  return state;
}

/**
 * An outage has to heal by itself. The first version of this retried twice and
 * gave up, so any outage longer than about half a minute left the tour unsaved
 * with the badge saying "retrying" and nothing retrying.
 */

test.afterEach(async ({ page }, testInfo) => {
  if (testInfo.status !== testInfo.expectedStatus) {
    await dumpSaveDiagnostics(page, 'outage:' + testInfo.title.slice(0, 40));
  }
});

test('a save that failed during an outage recovers on its own', async ({ page }) => {
  test.setTimeout(240000);
  await openSavedProject(page);
  const fault = failSyncUntilCleared(page);

  const requests: string[] = [];
  page.on('request', r => {
    if (r.method() === 'POST' && r.url().includes('/api/project/snapshot/sync')) requests.push(r.url());
  });

  const nameInput = page.locator('#project-name-input');
  await nameInput.fill('Outage Draft');
  await nameInput.blur();

  // A real outage: long enough that a couple of attempts are spent inside it.
  await expect.poll(() => fault.served, { timeout: 30000 }).toBeGreaterThan(3);
  await expect(page.getByTestId('save-status')).toContainText(/Not saved|Unsaved/, { timeout: 10000 });

  fault.failing = false;
  const before = requests.length;

  // No clicks, no reload: the connection came back and the app has to notice.
  await expect.poll(() => requests.length, { timeout: 60000 }).toBeGreaterThan(before);
  await expect(page.getByTestId('save-status')).toHaveText('All changes saved', { timeout: 30000 });
});

/**
 * The work done during an outage must survive the reload that follows it. This
 * is the path that used to find the local draft, throw it away, load the server
 * copy and then report the work as saved.
 */
test('a draft written during an outage is restored after a reload', async ({ page }) => {
  test.setTimeout(240000);
  await openSavedProject(page);
  const fault = failSyncUntilCleared(page);

  const nameInput = page.locator('#project-name-input');
  await nameInput.fill('Outage Draft Survives');
  await nameInput.blur();
  await expect.poll(() => fault.served, { timeout: 30000 }).toBeGreaterThan(2);

  fault.failing = false;
  await page.reload();
  await waitForBuilderShellReady(page);

  // The field catches up after the project lands, so poll rather than read once.
  await expect(nameInput).toHaveValue('Outage Draft Survives', { timeout: 30000 });
  await expect(page.getByTestId('save-status')).toHaveText('All changes saved', { timeout: 40000 });
});

/**
 * The other half of the draft restore: when the image really is gone, the work
 * still comes back. The old gate discarded the whole draft because one scene's
 * image did not answer, which loses typed work to protect a file that is not
 * coming - and the builder already has an honest way to say a panorama is
 * missing.
 */
test('a draft whose image is gone is restored with that scene marked missing', async ({ page }) => {
  test.setTimeout(240000);
  await openSavedProject(page);
  const fault = failSyncUntilCleared(page);

  const nameInput = page.locator('#project-name-input');
  await nameInput.fill('Outage Draft Survives');
  await nameInput.blur();
  await expect.poll(() => fault.served, { timeout: 30000 }).toBeGreaterThan(2);
  fault.failing = false;

  // The first scene's photo is gone from the server: every image request 404s.
  await page.route((url) => url.pathname.includes('/file/'), async (route) => {
    await route.fulfill({ status: 404, contentType: 'text/plain', body: 'gone' });
  });

  await page.reload();
  await waitForBuilderShellReady(page);

  await expect(nameInput).toHaveValue('Outage Draft Survives', { timeout: 40000 });
  await expect(page.getByTestId('viewer-image-missing')).toBeVisible({ timeout: 40000 });
});
