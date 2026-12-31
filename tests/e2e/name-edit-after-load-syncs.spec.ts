import { test, expect } from '@playwright/test';
import path from 'path';
import { loadProjectZipAndWait, resetClientState, setupAuthentication, waitForBuilderShellReady } from './e2e-helpers';

const LINKED_ZIP = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_linked.vt.zip');

/**
 * A name typed once the project has arrived must be saved.
 *
 * load-window-keystrokes covers the other half of this: a name typed while the
 * project is still loading must not be silently lost, and the field is now closed
 * for the whole load so it cannot take one. That leaves the ordinary path
 * unguarded - and it is the path a person actually uses: the tour opens, they
 * rename it, and the rename has to reach the server. Closing a field to fix a
 * loss bug is only correct if the field still works the moment it opens.
 */
test('a name typed after the project has loaded is saved', async ({ page }) => {
  test.setTimeout(180000);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await waitForBuilderShellReady(page);
  await loadProjectZipAndWait(page, LINKED_ZIP, 90000);

  const nameInput = page.locator('#project-name-input');
  await expect(nameInput).toBeEnabled({ timeout: 60000 });

  /* Registered before the typing: the app takes the name on blur, a moment after
     the fill, so a listener attached afterwards misses the request it is waiting
     for. That mistake made load-window-keystrokes read zero syncs for a save that
     had happened. */
  const syncs: string[] = [];
  page.on('request', r => {
    if (r.method() === 'POST' && r.url().includes('/api/project/snapshot/sync')) syncs.push(r.url());
  });

  const renamed = 'Renamed After Load';
  await nameInput.fill(renamed);
  await nameInput.blur();

  await expect(nameInput).toHaveValue(renamed);
  await expect.poll(() => syncs.length, { timeout: 30000 }).toBeGreaterThan(0);

  /* The field and the project have to agree. A field that shows the new name
     while the project still holds the old one is the silent loss this pair of
     specs exists for, in its quietest form. */
  await expect
    .poll(async () => {
      const state = await page.evaluate(() => (window as any).__RE_STATE__);
      return state?.tourName ?? null;
    }, { timeout: 15000 })
    .toBe(renamed);
});
