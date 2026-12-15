import { test, expect } from '@playwright/test';
import path from 'path';
import { fileURLToPath } from 'url';
import { setupAIObservability, setupAuthentication } from './ai-helper';
import { clickStartBuildingIfVisible, waitForSidebarInteractive } from './e2e-helpers';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const FIXTURES_DIR = path.join(__dirname, 'fixtures');
const IMAGE_PATH = path.join(FIXTURES_DIR, 'image.jpg');

test.describe('Error Recovery Scenarios', () => {
    test.beforeEach(async ({ page }) => {
        await setupAIObservability(page);
        await setupAuthentication(page, 'dev-token');
        await page.goto('/builder');
        await page.evaluate(async () => {
            localStorage.clear();
            sessionStorage.clear();
            const dbs = await window.indexedDB.databases();
            dbs.forEach(db => { if (db.name) window.indexedDB.deleteDatabase(db.name); });
        });
        await page.reload();
    });

    test('4.1: Network failure during upload should trigger retry', async ({ page }) => {
        test.setTimeout(120000);

        let failCount = 0;
        await page.route('**/api/media/process-full*', async route => {
            if (failCount < 1) {
                failCount++;
                await route.fulfill({ status: 500, body: 'Internal Server Error' });
            } else {
                await route.continue();
            }
        });

        const fileInput = page.locator('input[type="file"][accept*="image"]');
        await fileInput.setInputFiles(IMAGE_PATH);

        // Verify retry notification (using a regex that matches the notification text)
        await expect(page.locator('text=/Retrying/i')).toBeVisible({ timeout: 30000 });

        // Verify eventual success
        await clickStartBuildingIfVisible(page, 60000);
        await waitForSidebarInteractive(page, 60000);

        await expect(page.locator('.scene-item')).toBeVisible();
    });

    test('4.3: Invalid JSON in project file should handle gracefully', async ({ page }) => {
        const fileInput = page.locator('input[type="file"][accept*=".zip"]');

        // Using an image file as a dummy "zip" which will fail to parse as a project
        const dummyFile = path.join(FIXTURES_DIR, 'image.jpg');
        await fileInput.setInputFiles(dummyFile);

        // Verify error message
        await expect(page.locator('text=/Failed to load project/i')).toBeVisible({ timeout: 10000 });

        // App should not crash
        await expect(page.locator('#sidebar')).toBeVisible();
    });

    test('4.4: Browser refresh during save should trigger recovery modal', async ({ page }) => {
        test.setTimeout(120000);

        // 1. Create a project
        const fileInput = page.locator('input[type="file"][accept*="image"]');
        await fileInput.setInputFiles(IMAGE_PATH);
        await clickStartBuildingIfVisible(page, 30000);
        await waitForSidebarInteractive(page, 30000);

        // 2. Start save
        const saveBtn = page.getByRole('button', { name: 'Save to Server', exact: true });
        await expect(saveBtn).toBeVisible();

        // Mock save to be slow so we can refresh during it. The server save
        // writes the project through the snapshot sync endpoint, not
        // /api/project/save, so mocking that one delayed nothing.
        await page.route('**/api/project/snapshot/sync', async route => {
            await new Promise(r => setTimeout(r, 10000));
            await route.continue();
        });

        // The save dialog has to be answered, or no save is ever in flight.
        const dialogSave = page.getByRole('button', { name: /Save to Server \(Default\)/i }).first();
        const saveInFlight = page.waitForRequest('**/api/project/snapshot/sync', { timeout: 15000 });
        await saveBtn.click();
        await dialogSave.click({ timeout: 10000 }).catch(() => undefined);

        // 3. Refresh mid-save, once the request is genuinely in flight. Reloading
        // before the save started proved nothing: there was no journal entry to find.
        await saveInFlight;
        await page.reload();

        // 4. Verify recovery modal. A save is journalled now, so the prompt has to
        // name the save rather than calling it an upload.
        await expect(page.getByRole('dialog')).toBeVisible({ timeout: 15000 });
        await expect(page.getByText('Unfinished Work Detected')).toBeVisible();
        await expect(page.getByText('Your save was interrupted')).toBeVisible();

        // 5. Dismiss
        await page.getByRole('button', { name: 'Discard' }).click();
        await expect(page.getByText('Unfinished Work Detected')).not.toBeVisible();
    });
});
