import { test, expect, Page } from '@playwright/test';
import path from 'path';
import { setupAIObservability } from './ai-helper';
import {
  loadProjectZipAndWait,
  resetClientState,
  setupAuthentication,
  waitForBuilderShellReady,
} from './e2e-helpers';

const LINKED_ZIP = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_linked.vt.zip');

const saveControl = (page: Page) => page.getByRole('button', { name: /^Save/ }).first();

/**
 * A reloaded project has to be a project you can still work on. Loading used to
 * re-open the "Upload Summary" modal, which left the app believing a modal was
 * open with nothing on screen to close it, and every control that asks
 * "is a modal open" - Publish, Teaser, Save - stayed disabled for the rest of
 * the session.
 */
test.describe('A reloaded project stays usable', () => {
  test('publish is available after a reload and save follows an edit', async ({ page }) => {
    test.setTimeout(280000);
    await setupAIObservability(page);
    await setupAuthentication(page, 'dev-token');
    await resetClientState(page, { authToken: 'dev-token' });
    await waitForBuilderShellReady(page);

    await loadProjectZipAndWait(page, LINKED_ZIP, 90000);
    await page.waitForTimeout(1500);

    await page
      .waitForFunction(() => Boolean((window as any).__RE_STATE__?.sessionId), undefined, { timeout: 120000 })
      .catch(() => undefined);

    await page.reload();
    await waitForBuilderShellReady(page);
    await expect
      .poll(
        async () => page.evaluate(() => ((window as any).__RE_STATE__?.sceneOrder ?? []).length),
        { timeout: 120000 }
      )
      .toBeGreaterThan(0);
    await page.waitForTimeout(3000);

    // Nothing may be sitting open that nobody can close.
    await expect(page.locator('[role="dialog"]')).toHaveCount(0);

    // The tour has a hotspot, so Publish is ready.
    await expect(page.getByRole('button', { name: 'Publish Tour' })).toBeEnabled({ timeout: 20000 });

    // Save is not gated on unsaved changes: the only thing that ever disabled
    // it was the modal that nobody could close, so after the fix it is usable
    // on a freshly loaded project and still usable after an edit.
    await expect(saveControl(page)).toBeEnabled({ timeout: 15000 });

    // An edit has to leave it available.
    const nameInput = page.locator('input[type="text"]').first();
    await expect(nameInput).toBeVisible({ timeout: 10000 });
    await nameInput.fill('Renamed After Reload');
    await nameInput.blur();
    await expect(saveControl(page)).toBeEnabled({ timeout: 15000 });
  });
});
