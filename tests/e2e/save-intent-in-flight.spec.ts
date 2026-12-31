import { expect, test } from '@playwright/test';
import path from 'path';
import { setupAIObservability } from './ai-helper';
import {
  dumpSaveDiagnostics,
  loadProjectZipAndWait,
  resetClientState,
  setupAuthentication,
  waitForBuilderShellReady,
} from './e2e-helpers';

const LINKED_ZIP = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_linked.vt.zip');

/* An edit made while a save is in flight has to reach the server.
   A save used to clear the tab's unsaved flag unconditionally when it finished,
   so anything typed during the request was marked clean and never sent - no
   draft, no restore, just a slow connection and a person typing. This holds a
   save open on purpose, edits during it, then lets the save finish. */

test.afterEach(async ({ page }, testInfo) => {
  if (testInfo.status !== testInfo.expectedStatus) {
    await dumpSaveDiagnostics(page, 'intent:' + testInfo.title.slice(0, 40));
  }
});

test('an edit made while a save is in flight is still sent', async ({ page }) => {
  test.setTimeout(300000);
  await setupAIObservability(page);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await waitForBuilderShellReady(page);
  await loadProjectZipAndWait(page, LINKED_ZIP, 90000);
  await expect(page.getByTestId('save-status')).toHaveText('All changes saved', { timeout: 60000 });

  let held = false;
  let release: () => void = () => {};
  const released = new Promise<void>(resolve => {
    release = resolve;
  });
  const bodies: string[] = [];

  await page.route('**/api/project/snapshot/sync', async route => {
    bodies.push(route.request().postData() || '');
    if (!held) {
      held = true;
      await released;
    }
    await route.continue();
  });

  const nameInput = page.locator('#project-name-input');

  // First edit: starts a save, which the route above holds open.
  await nameInput.fill('First Edit');
  await nameInput.blur();
  await expect.poll(() => bodies.length, { timeout: 30000 }).toBeGreaterThan(0);

  // Second edit, while that save is still in the air.
  await nameInput.fill('Second Edit');
  await nameInput.blur();
  await page.waitForTimeout(1000);

  /* Say which failure this is. If the app never took the name, the edit never
     reached it and the missing request is a typing race; if the app holds
     "Second Edit" and still sends nothing, the save intent really was lost.
     Without this the two read the same from a gate dump. */
  const appName = await page.evaluate(() => (window as any).__RE_STATE__?.tourName ?? null);
  expect(appName, `the app holds "${appName}" after the second edit, not "Second Edit"`).toBe(
    'Second Edit',
  );

  release();

  // The second edit has to reach the server in a later request.
  await expect
    .poll(() => bodies.filter(body => body.includes('Second Edit')).length, { timeout: 60000 })
    .toBeGreaterThan(0);
  await expect(page.getByTestId('save-status')).toHaveText('All changes saved', { timeout: 60000 });

  // And the server agrees.
  const stored = await page.evaluate(async () => {
    const id = (window as any).__RE_STATE__?.sessionId;
    const token = localStorage.getItem('auth_token');
    const res = await fetch(`/api/project/dashboard/projects/${id}`, {
      headers: token ? { Authorization: `Bearer ${token}` } : {},
      credentials: 'include',
    });
    const json = await res.json();
    return json?.projectData?.tourName ?? '';
  });
  expect(stored).toBe('Second Edit');
});
