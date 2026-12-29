import { test, expect, Page } from '@playwright/test';
import path from 'path';
import { setupAIObservability } from './ai-helper';
import {
  clickStartBuildingIfVisible,
  imageUploadInput,
  resetClientState,
  setupAuthentication,
  waitForBuilderShellReady,
  waitForSidebarInteractive,
} from './e2e-helpers';

/* Two distinct committed panoramas. The second one used to be a local rig
   image that was never in the repo, so this spec died on ENOENT in CI before
   it touched the app. */
const IMAGES = [
  path.resolve(process.cwd(), 'tests/e2e/fixtures/image.jpg'),
  path.resolve(process.cwd(), 'tests/e2e/fixtures/image2.jpg'),
];

const readSessionId = (page: Page) =>
  page.evaluate(() => ((window as any).__RE_STATE__?.sessionId ?? '') as string);

const sceneCount = (page: Page) =>
  page.evaluate(() => {
    const s = (window as any).__RE_STATE__ ?? {};
    return Array.isArray(s.sceneOrder) ? s.sceneOrder.length : 0;
  });

/**
 * The other half of the reload break: when the stored tour cannot be reopened,
 * the builder must not write anything. An empty builder that saves itself
 * beside the real tour is how a broker loses an afternoon and cannot tell
 * which of the two is the tour they built.
 *
 * The failure is forced, so this is the exact case the guard exists for.
 */
test.describe('A builder that could not reopen its tour does not save', () => {
  test('nothing is written while the stored tour has not loaded', async ({ page }) => {
    test.setTimeout(300000);
    await setupAIObservability(page);
    await setupAuthentication(page, 'dev-token');
    await resetClientState(page, { authToken: 'dev-token' });
    await waitForBuilderShellReady(page);

    await imageUploadInput(page).setInputFiles(IMAGES);
    await clickStartBuildingIfVisible(page);
    await waitForSidebarInteractive(page);

    await expect.poll(async () => sceneCount(page), { timeout: 180000 }).toBe(2);

    let sessionId = '';
    await expect
      .poll(
        async () => {
          sessionId = await readSessionId(page);
          return sessionId;
        },
        { timeout: 180000, message: 'the builder must store the project before this test can break its reload' }
      )
      .not.toBe('');

    // Every write the builder makes, from here on, is recorded.
    const writes: string[] = [];
    page.on('request', request => {
      if (request.method() !== 'POST') return;
      const pathname = new URL(request.url()).pathname;
      if (pathname.startsWith('/api/project/')) writes.push(pathname);
    });

    // The stored tour cannot be read this time.
    await page.route(
      url => url.pathname === `/api/project/dashboard/projects/${sessionId}`,
      route => route.fulfill({ status: 503, contentType: 'application/json', body: '{}' })
    );

    await page.reload();
    await waitForBuilderShellReady(page);

    await expect(page.getByTestId('boot-restore-notice')).toBeVisible({ timeout: 60000 });

    // Make the empty builder dirty: this is the edit that used to become a save.
    await imageUploadInput(page).setInputFiles([IMAGES[0]]);
    await page.waitForTimeout(15000);

    // The write assertion comes first on purpose: it is the one that has to go
    // red when the guard is removed, not the message that explains it.
    expect(
      writes,
      'the builder must not write while the tour it was asked to open has not loaded'
    ).toEqual([]);

    // And it says why, so the user is not left guessing why nothing saves.
    /* The sentence this asserts is the one the app ships. It used to be
       "Saving is off until it loads, so nothing can overwrite it." as its own
       line; the notice was shortened for legibility in bcab4701 and the reason
       now carries it mid-sentence, lowercase. Match the sentence, not a
       capital that no longer exists. */
    await expect(page.getByTestId('boot-restore-notice')).toContainText(
      'saving is off until it loads'
    );
  });
});
