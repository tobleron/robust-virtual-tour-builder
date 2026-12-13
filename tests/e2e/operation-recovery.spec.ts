import { test, expect } from '@playwright/test';
import path from 'path';
import { setupAIObservability, setupAuthentication } from './ai-helper';
import { loadProjectZipAndWait } from './e2e-helpers';

test.describe('Operation Recovery', () => {
  const desktopPath = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour.vt.zip');

  test.beforeEach(async ({ page }) => {
    await setupAuthentication(page, 'dev-token');
    await setupAIObservability(page);
    await page.goto('/builder');
    await page.evaluate(async () => {
      localStorage.clear();
      sessionStorage.clear();
      const dbs = await window.indexedDB.databases();
      dbs.forEach((db) => { if (db.name) window.indexedDB.deleteDatabase(db.name); });
    });
    await page.reload();
    await loadProjectZipAndWait(page, desktopPath, 60000);
    for (const name of [/Start Building/i, /^Close$/i, /^Continue$/i]) {
      const button = page.getByRole('button', { name }).first();
      if (await button.isVisible().catch(() => false)) {
        await button.click({ force: true }).catch(() => {});
        await page.waitForTimeout(500);
      }
    }
  });

  test('should show recovery prompt after interrupted save', async ({ page }) => {
    // 1. Mock slow save
    await page.route('**/api/project/save', async route => {
      // Never fulfill, just hang to simulate interruption (longer than the wait)
      await new Promise(r => setTimeout(r, 20000));
    });

    // 2. Trigger manual save (which uses the journal)
    const saveBtn = page.getByRole('button', { name: 'Save' });
    await expect(saveBtn).toBeVisible();
    await saveBtn.click();

    // Wait for the 2000ms debounce in SidebarActions to trigger the actual save
    await page.waitForTimeout(3000);

    // 3. Reload page immediately
    await page.reload();

    // 4. Expect recovery prompt
    await expect(page.getByText('Incomplete Uploads Detected')).toBeVisible({ timeout: 15000 });

    // 5. Discard
    await page.getByRole('button', { name: 'Discard' }).click();

    // 6. Verify prompt is gone
    await expect(page.getByText('Incomplete Uploads Detected')).toBeHidden();
  });
});
