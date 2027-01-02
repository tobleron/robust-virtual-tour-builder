import { test, expect } from '@playwright/test';
import path from 'path';
import { loadProjectZipAndWait, resetClientState, setupAuthentication, waitForBuilderShellReady, dumpSaveDiagnostics } from './e2e-helpers';

/* A failing run has to say why nothing was sent: the gate's inputs, the
   timer's view at the moment the send was due, and the name-field history
   that shows whether the field ever dispatched what the state holds. */
test.afterEach(async ({ page }, testInfo) => {
  if (testInfo.status !== testInfo.expectedStatus) {
    await dumpSaveDiagnostics(page, 'repro:' + testInfo.title.slice(0, 40));
  }
});

const LINKED_ZIP = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_linked.vt.zip');

/**
 * The shape a person actually produces: one key at a time, on a project that has
 * already settled.
 *
 * The reopen spec now fills the name in a single event, because keys typed into a
 * field that React re-renders mid-sequence are lost and that is a rig artifact
 * rather than something a person can do. The human path still has to be covered
 * somewhere: a person types into a field that is stable, the debounce in
 * UseSidebarProcessing has to pick the text up, the project has to take it, and
 * the save has to carry it. This spec is that path, and nothing else in the suite
 * types a name key by key on a settled project.
 */
test('a name typed key by key on a settled project lands and is saved', async ({ page }) => {
  test.setTimeout(240000);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await waitForBuilderShellReady(page);
  await loadProjectZipAndWait(page, LINKED_ZIP, 90000);

  const badge = page.getByTestId('save-status');
  const nameInput = page.locator('#project-name-input');
  await expect(badge).toHaveText('All changes saved', { timeout: 30000 });
  await expect(nameInput).toBeEnabled({ timeout: 30000 });

  const typed = 'Typed One Key At A Time';
  const syncRequests: { url: string; hasName: boolean }[] = [];
  page.on('request', request => {
    if (request.method() === 'POST' && request.url().includes('/api/project/snapshot/sync')) {
      syncRequests.push({
        url: request.url(),
        hasName: (request.postData() ?? '').includes(typed),
      });
    }
  });

  await nameInput.click();
  await nameInput.press(process.platform === 'darwin' ? 'Meta+a' : 'Control+a');
  await nameInput.pressSequentially(typed, { delay: 40 });
  await nameInput.blur();

  /* The field first, then the project, then the wire: a name that never reached
     the reducer shows up here as a field holding something else, which is a
     different failure from a name the project took and the save did not send. */
  await expect(nameInput).toHaveValue(typed, { timeout: 15000 });
  await expect
    .poll(
      async () => page.evaluate(() => ((window as any).__RE_STATE__?.tourName ?? '') as string),
      { timeout: 20000 },
    )
    .toBe(typed);
  await expect
    .poll(() => syncRequests.some(request => request.hasName), { timeout: 30000 })
    .toBe(true);
  await expect(badge).toHaveText('All changes saved', { timeout: 30000 });
});
