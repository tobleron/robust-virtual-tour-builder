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

const readState = (page: Page) =>
  page.evaluate(() => {
    const s = (window as any).__RE_STATE__ ?? {};
    return {
      sessionId: (s.sessionId ?? null) as string | null,
      tourName: (s.tourName ?? null) as string | null,
      sceneCount: Array.isArray(s.sceneOrder) ? s.sceneOrder.length : 0,
    };
  });

/**
 * The reload break a broker hits: the tour is open, the tab is reloaded, and the
 * builder comes back empty. The builder has to come back to the tour it had
 * open, without the user doing anything.
 */
test.describe('The builder reopens the tour that was open', () => {
  test('reloading the tab brings the same tour back with its scenes', async ({ page }) => {
    test.setTimeout(300000);
    await setupAIObservability(page);
    await setupAuthentication(page, 'dev-token');
    await resetClientState(page, { authToken: 'dev-token' });
    await waitForBuilderShellReady(page);

    await imageUploadInput(page).setInputFiles(IMAGES);
    await clickStartBuildingIfVisible(page);
    await waitForSidebarInteractive(page);

    await expect
      .poll(async () => (await readState(page)).sceneCount, { timeout: 180000 })
      .toBe(2);

    // The project only has an id once the server has stored it.
    let sessionId = '';
    await expect
      .poll(
        async () => {
          sessionId = (await readState(page)).sessionId ?? '';
          return sessionId;
        },
        { timeout: 180000, message: 'the builder must store the project before a reload can reopen it' }
      )
      .not.toBe('');

    const before = await readState(page);

    // The address bar names the open project, which is what a reload asks for.
    await expect
      .poll(async () => new URL(page.url()).searchParams.get('projectId'), { timeout: 30000 })
      .toBe(sessionId);

    await page.reload();
    await waitForBuilderShellReady(page);

    await expect
      .poll(async () => (await readState(page)).sceneCount, { timeout: 180000 })
      .toBe(2);

    const after = await readState(page);
    expect(after.sessionId, 'the reopened builder must be the same project').toBe(before.sessionId);
    expect(after.tourName, 'the reopened tour keeps its name').toBe(before.tourName);
    await expect(page.getByTestId('boot-restore-notice')).toHaveCount(0);
  });
});
