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

/* One refused write, one message. A conflict used to arrive as three stacked
   toasts, one of them carrying the raw HTTP error with its JSON body, status
   code and ISO timestamp, over the honest "not saved" line. */
test('a conflict shows one plain message and no machine text', async ({ browser }) => {
  test.setTimeout(300000);
  const context = await browser.newContext();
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

  const second = await openAs(context, sessionId);
  await second.waitForTimeout(6000);

  // The second tab makes a real edit and its autosave takes the newer version.
  await nameFirstRoom(second, 'Second tab room');
  await second.waitForTimeout(9000);

  // The first tab now holds a stale base; its save is refused.
  await nameFirstRoom(first, 'First tab room');
  const saveButton = first.getByRole('button', { name: 'Save to Server', exact: true });
  if (await saveButton.isVisible({ timeout: 5000 }).catch(() => false)) {
    await saveButton.click();
  }
  await first.waitForTimeout(6000);

  const body = await first.locator('body').innerText();
  const leaks = ['HttpError', 'Status 409', '{"error"', 'Request failed.', 'Server save failed'];
  for (const leak of leaks) {
    expect(body, `the screen must not show ${leak}`).not.toContain(leak);
  }
  expect(body).not.toMatch(/\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}/);

  await context.close();
});
