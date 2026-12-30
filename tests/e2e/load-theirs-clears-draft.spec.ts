import { expect, test, Page, BrowserContext } from '@playwright/test';
import path from 'path';
import { setupAIObservability } from './ai-helper';
import { loadProjectZipAndWait, resetClientState, setupAuthentication, waitForBuilderShellReady } from './e2e-helpers';

const LINKED_ZIP_PATH = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_linked.vt.zip');

const sessionIdOf = (page: Page) =>
  page.evaluate(() => ((window as any).__RE_STATE__?.sessionId ?? '') as string);

const badgeText = (page: Page) => page.getByTestId('save-status').innerText();

/* "Load theirs" has to leave the tab on the server's copy with nothing left
   over from the copy it discarded. The draft record lives in localStorage, not
   in the autosave store, so clearing the autosave was not enough: the reload
   found the draft again, could not apply it, and the badge said "Not saved -
   last session's changes were not restored" over a project the person had just
   chosen. */
test('Load theirs lands on the server copy with a saved badge', async ({ browser }) => {
  test.setTimeout(300000);
  const context: BrowserContext = await browser.newContext();
  const first = await context.newPage();
  await setupAIObservability(first);
  await setupAuthentication(first, 'dev-token');
  await resetClientState(first, { authToken: 'dev-token' });
  await waitForBuilderShellReady(first);
  await loadProjectZipAndWait(first, LINKED_ZIP_PATH, 90000);

  let sessionId = '';
  await expect
    .poll(async () => (sessionId = await sessionIdOf(first)), { timeout: 120000 })
    .not.toBe('');

  // A second tab on the same project takes the newer version.
  const second = await context.newPage();
  await setupAIObservability(second);
  await setupAuthentication(second, 'dev-token');
  await second.goto(`/builder?projectId=${sessionId}`);
  await waitForBuilderShellReady(second);
  await second.waitForTimeout(6000);
  const secondName = second.locator('#project-name-input');
  await secondName.fill('Second Tab Name');
  await secondName.blur();
  await second.waitForTimeout(9000);

  // The first tab's edit is refused and it is offered the choice.
  const firstName = first.locator('#project-name-input');
  await firstName.fill('First Tab Name');
  await firstName.blur();
  await expect(first.getByTestId('save-status-load-theirs')).toBeVisible({ timeout: 60000 });
  await expect(badgeText(first)).resolves.toContain('changed somewhere else');

  await first.getByTestId('save-status-load-theirs').click();

  // It reloads onto the server's copy, and says so.
  await expect.poll(async () => badgeText(first), { timeout: 90000 }).toBe('All changes saved');
  await expect(badgeText(first)).resolves.not.toContain('not restored');
  await expect(first.locator('.scene-item')).toHaveCount(2);
  await expect(first.locator('[id^="hs-react-"]')).toHaveCount(1);
});
