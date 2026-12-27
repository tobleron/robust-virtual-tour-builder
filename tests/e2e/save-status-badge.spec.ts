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

/* Renaming the tour is the plainest edit there is: it is one field, it does not
   depend on a row menu opening, and it is a structural change, so it marks the
   tab dirty exactly like a room rename does. The row menu version of this timed
   out in CI waiting for the menuitem to appear. */
const nameFirstRoom = async (page, name: string) => {
  const input = page.locator('#project-name-input');
  await expect(input).toBeVisible();
  await input.fill(name);
  await input.press('Enter');
  await page.waitForTimeout(800);
};

/* The badge is the only answer to "did that save?". It has to say saved,
   unsaved, or not saved - and the last one has to be reachable, because a save
   that failed and a save that landed used to look identical: there was nothing
   on screen at all. */
test('the save badge says saved, unsaved, and not saved', async ({ page }) => {
  test.setTimeout(300000);
  await setupAIObservability(page);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await waitForBuilderShellReady(page);
  await loadProjectZipAndWait(page, LINKED_ZIP_PATH, 90000);

  const badge = page.getByTestId('save-status');
  await expect(badge).toBeVisible({ timeout: 30000 });

  // A tour that just loaded is the one the server holds.
  await expect(badge).toHaveText(/All changes saved/, { timeout: 60000 });

  // An edit is unsaved the moment it happens.
  await nameFirstRoom(page, 'Badge room');
  await expect(badge).toHaveText(/Unsaved changes/, { timeout: 10000 });

  // And it settles back once the write lands.
  await expect(badge).toHaveText(/All changes saved/, { timeout: 90000 });

  // A refused write must not read as saved, and must not print the machine text.
  await page.route('**/snapshot/sync', route =>
    route.fulfill({
      status: 500,
      contentType: 'application/json',
      body: JSON.stringify({ error: 'Save failed' }),
    }),
  );
  await nameFirstRoom(page, 'Badge room two');
  await expect(badge).toHaveText(/Not saved/, { timeout: 90000 });
  const badgeText = (await badge.innerText()) ?? '';
  expect(badgeText).not.toContain('Http');
  expect(badgeText).not.toContain('500');
  expect(badgeText).not.toMatch(/\d{4}-\d{2}-\d{2}T/);

  /* And nothing else on the page carries the machine string either: the toast
     that used to print "HttpError: Status 500" and the JSON body sits next to
     the badge. */
  const pageText = await page.locator('body').innerText();
  expect(pageText).not.toContain('HttpError');
  expect(pageText).not.toContain('Status 500');
  expect(pageText).not.toContain('{"error"');
  expect(pageText).not.toMatch(/\d{4}-\d{2}-\d{2}T\d{2}:\d{2}/);
});
