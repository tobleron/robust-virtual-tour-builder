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
    // Seed the journal the way an interrupted save leaves it: an entry that
    // never reached a terminal state. The journal lives in IndexedDB through
    // idb-keyval (database "keyval-store", store "keyval", key
    // "operation_journal"), and the recovery check only consults the
    // localStorage emergency queue when that record exists, so the record is
    // what has to be written here.
    await page.evaluate(async () => {
      const seededJournal = {
        entries: [
          {
            id: 'e2e-interrupted-save',
            operation: 'SaveProject',
            status: 'InProgress',
            startTime: Date.now() - 60000,
            context: {
              sceneCount: 1,
              tourName: 'Seeded Project',
              filename: 'seeded.vt.zip',
              stage: 'started',
            },
            retryable: true,
          },
        ],
        version: 2,
      };

      await new Promise<void>((resolve, reject) => {
        const request = indexedDB.open('keyval-store', 1);
        request.onupgradeneeded = () => {
          if (!request.result.objectStoreNames.contains('keyval')) {
            request.result.createObjectStore('keyval');
          }
        };
        request.onerror = () => reject(request.error);
        request.onsuccess = () => {
          const db = request.result;
          const tx = db.transaction('keyval', 'readwrite');
          tx.objectStore('keyval').put(seededJournal, 'operation_journal');
          tx.oncomplete = () => resolve();
          tx.onerror = () => reject(tx.error);
        };
      });
    });

    await page.reload();

    // The prompt is titled "Incomplete Uploads Detected" only when every
    // interrupted entry is an image upload. The seeded entry is a save, so the
    // app titles it "Unfinished Work Detected" and describes it as unfinished
    // work rather than unfinished images (src/components/RecoveryCheck.res).
    const prompt = page.getByText('Unfinished Work Detected');
    await expect(prompt).toBeVisible({ timeout: 20000 });
    await expect(page.getByText('We found work from your last session that did not finish.')).toBeVisible();

    await page.getByRole('button', { name: 'Discard' }).click();

    await expect(prompt).toBeHidden();
  });
});
