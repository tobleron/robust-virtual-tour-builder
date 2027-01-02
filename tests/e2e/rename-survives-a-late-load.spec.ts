import { test, expect } from '@playwright/test';
import path from 'path';
import { loadProjectZipAndWait, renameProject, resetClientState, setupAuthentication, waitForBuilderShellReady, dumpSaveDiagnostics } from './e2e-helpers';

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
 * A rename has to survive a project response that arrives after it.
 *
 * The failure this reproduces is a race, and waiting for a loaded shard to line
 * up is not a way to test a race: across three full heads the same two specs
 * failed in two different modes, one where the field kept the person's name and
 * one where it lost it. So the ordering is forced instead of hoped for - the
 * project's own load response is delayed by several seconds, the rename happens
 * while it is still in flight, and the spec then requires the name to be there
 * after the response has landed.
 *
 * This is the shape of the reopen bug: a copy of the project arrives carrying the
 * server's name, and the field adopts it, so the person's typing is discarded
 * with the save intent already clean and nothing ever sent.
 */
test('a rename survives a project load that lands after it', async ({ page }) => {
  test.setTimeout(240000);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await waitForBuilderShellReady(page);
  await loadProjectZipAndWait(page, LINKED_ZIP, 90000);

  const badge = page.getByTestId('save-status');
  await expect(badge).toHaveText('All changes saved', { timeout: 30000 });

  /* From here every project response is held back for eight seconds. A person
     reloads, sees the tour, and renames it while the app is still waiting for
     the copy of the project it asked for. */
  await page.route('**/api/project/dashboard/projects/**', async route => {
    if (route.request().method() !== 'GET') return route.continue();
    await new Promise(resolve => setTimeout(resolve, 8000));
    return route.continue();
  });

  await page.reload();
  await waitForBuilderShellReady(page);
  await expect(page.locator('.scene-item')).toHaveCount(2, { timeout: 60000 });
  const nameInput = page.locator('#project-name-input');
  await expect(nameInput).toBeEnabled({ timeout: 60000 });

  const renamed = 'Renamed Before The Load Landed';
  const syncs: { hasName: boolean }[] = [];
  page.on('request', request => {
    if (request.method() === 'POST' && request.url().includes('/api/project/snapshot/sync')) {
      syncs.push({ hasName: (request.postData() ?? '').includes(renamed) });
    }
  });

  await renameProject(page, renamed);

  /* Past the delayed response: the field, the project and the wire all have to
     agree on the person's name, not on the one the copy carried. */
  await page.waitForTimeout(12000);
  await expect(nameInput).toHaveValue(renamed, { timeout: 15000 });
  await expect
    .poll(
      async () => page.evaluate(() => ((window as any).__RE_STATE__?.tourName ?? '') as string),
      { timeout: 20000 },
    )
    .toBe(renamed);
  expect(
    syncs.some(sync => sync.hasName),
    `no sync carried the rename after the delayed load: ${JSON.stringify(syncs)}`,
  ).toBe(true);
});
