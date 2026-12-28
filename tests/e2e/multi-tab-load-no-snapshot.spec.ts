import { expect, test, Page, BrowserContext } from '@playwright/test';
import path from 'path';
import { setupAIObservability } from './ai-helper';
import {
  loadProjectZipAndWait,
  resetClientState,
  setupAuthentication,
  waitForBuilderShellReady,
} from './e2e-helpers';

const LINKED_ZIP_PATH = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_linked.vt.zip');

const sessionIdOf = (page: Page) =>
  page.evaluate(() => ((window as any).__RE_STATE__?.sessionId ?? '') as string);

const openAs = async (context: BrowserContext, projectId: string): Promise<Page> => {
  const page = await context.newPage();
  await setupAIObservability(page);
  await setupAuthentication(page, 'dev-token');
  await page.goto(`/builder?projectId=${projectId}`);
  await waitForBuilderShellReady(page);
  return page;
};

const nameFirstRoom = async (page: Page, name: string) => {
  const firstRow = page.locator('.scene-item').first();
  await firstRow.getByRole('button', { name: /^Actions for / }).click();
  await page.getByRole('menuitem', { name: /Name this room/i }).click();
  const input = page.getByTestId('scene-room-name-input');
  await expect(input).toBeVisible();
  await input.fill(name);
  await input.press('Enter');
  await page.waitForTimeout(1500);
};

/* Opening a tour in a second window is not an edit. It used to be treated as
   one: the new tab took no baseline, considered the loaded state unsaved, and
   posted a snapshot, which advanced the server's version and made the tab that
   actually held the edit stale. "I opened it in another window to look" broke
   the first tab's next save. */
test('a tab that only opens the tour writes no snapshot', async ({ browser }) => {
  test.setTimeout(300000);
  const context = await browser.newContext();
  const owner = await context.newPage();
  await setupAIObservability(owner);
  await setupAuthentication(owner, 'dev-token');
  await resetClientState(owner, { authToken: 'dev-token' });
  await waitForBuilderShellReady(owner);
  await loadProjectZipAndWait(owner, LINKED_ZIP_PATH, 90000);

  let sessionId = '';
  await expect
    .poll(async () => (sessionId = await sessionIdOf(owner)), { timeout: 120000 })
    .not.toBe('');

  /* The tab that holds the work edits first, so the second window opens a tour
     that has real unsaved-to-this-tab state behind it - the case the verifier
     hit, where the new tab restored the shared draft and pushed it. */
  const firstRow = owner.locator('.scene-item').first();
  await firstRow.getByRole('button', { name: /^Actions for / }).click();
  await owner.getByRole('menuitem', { name: /Name this room/i }).click();
  const nameInput = owner.getByTestId('scene-room-name-input');
  await expect(nameInput).toBeVisible();
  await nameInput.fill('Owner room');
  await nameInput.press('Enter');
  await owner.waitForTimeout(9000);

  const watcher = await context.newPage();
  const snapshotPosts: string[] = [];
  watcher.on('request', request => {
    if (request.method() === 'POST' && /snapshot/i.test(request.url())) {
      snapshotPosts.push(request.url());
    }
  });
  await setupAIObservability(watcher);
  await setupAuthentication(watcher, 'dev-token');
  await watcher.goto(`/builder?projectId=${sessionId}`);
  await waitForBuilderShellReady(watcher);
  await watcher.waitForTimeout(9000);

  expect(snapshotPosts, 'a load must not post a snapshot').toEqual([]);
  /* And the badge has to agree with that: a tab that has written nothing is not
     "Unsaved changes". Loading a tour moves the structural revision on its own,
     so the badge used to say the tour was at risk while the write path correctly
     sent nothing. */
  await expect(watcher.getByTestId('save-status')).toContainText('All changes saved', {
    timeout: 20000,
  });

  /* The flush-on-hide path takes the same rule. Hiding a tab that changed
     nothing is not an edit either, and it used to be the other place a load
     turned into a write. */
  await watcher.evaluate(() => {
    Object.defineProperty(document, 'visibilityState', { value: 'hidden', configurable: true });
    document.dispatchEvent(new Event('visibilitychange'));
  });
  await watcher.waitForTimeout(4000);
  expect(snapshotPosts, 'hiding a tab that changed nothing must not post').toEqual([]);
  // And the tab that holds the work can still save: nothing B did made it stale.
  await owner.bringToFront();
  const saveButton = owner.getByRole('button', { name: 'Save to Server', exact: true });
  if (await saveButton.isVisible({ timeout: 5000 }).catch(() => false)) {
    await saveButton.click();
  }
  await owner.waitForTimeout(5000);
  const ownerBody = await owner.locator('body').innerText();
  expect(ownerBody).not.toContain('changed on the server');

  /* And the flag is not stuck the other way: an edit in the second tab does
     write. A tab that never saves would be just as wrong as one that always
     does. */
  await watcher.bringToFront();
  await watcher.evaluate(() => {
    Object.defineProperty(document, 'visibilityState', { value: 'visible', configurable: true });
  });
  const firstWatcherRow = watcher.locator('.scene-item').first();
  await firstWatcherRow.getByRole('button', { name: /^Actions for / }).click();
  await watcher.getByRole('menuitem', { name: /Name this room/i }).click();
  const watcherName = watcher.getByTestId('scene-room-name-input');
  await expect(watcherName).toBeVisible();
  await watcherName.fill('Watcher room');
  await watcherName.press('Enter');
  await watcher.waitForTimeout(12000);
  expect(snapshotPosts.length, 'an edit in the second tab must still save').toBeGreaterThan(0);
  await context.close();
});
