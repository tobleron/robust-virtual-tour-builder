import { test, expect } from '@playwright/test';
import path from 'path';
import { fileURLToPath } from 'url';
import { setupAIObservability } from './ai-helper';
import { loadProjectZipAndWait, resetClientState, uploadImageAndWaitForSceneCount, setupAuthentication } from './e2e-helpers';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const FIXTURES_DIR = path.join(__dirname, 'fixtures');
// The large-import case: a 29-scene project named Layan, built by
// fixtures/setup_fixtures.mjs. It used to be a client archive that no longer
// exists in the repo; the assertions below were never wrong, the fixture was.
const ZIP_PATH = path.resolve(process.cwd(), 'tests/e2e/fixtures/layan_complete_tour.zip');
const IMAGE_PATH = path.join(FIXTURES_DIR, 'image.jpg');
const IMAGE2_PATH = path.join(FIXTURES_DIR, 'image2.jpg');

test.describe('Ingestion Pipeline', () => {
  test.beforeEach(async ({ page }) => {
    await setupAIObservability(page);
    await setupAuthentication(page, 'dev-token');
    await resetClientState(page, { authToken: 'dev-token' });
  });

  test('should upload layan_complete_tour.zip and load the project', async ({ page }) => {
    await loadProjectZipAndWait(page, ZIP_PATH, 30000);

    await expect(page.locator('.scene-item')).toHaveCount(29, { timeout: 30000 });
    await expect(page.locator('input[placeholder="New Tour..."]')).toHaveValue(/Layan/i, { timeout: 10000 });
  });

  test('should upload images and create new scenes', async ({ page }) => {
    await uploadImageAndWaitForSceneCount(page, IMAGE_PATH, 1, 30000);
  });

  // Regression: the sidebar used to memoise its click handler on activeIndex
  // alone. After an upload the list rendered the new scene but the handler still
  // held the shorter scenes array, so clicking the new thumbnail did nothing
  // until some other scene changed. A person sees a dead thumbnail.
  test('clicking a newly uploaded scene opens it', async ({ page }) => {
    await uploadImageAndWaitForSceneCount(page, IMAGE_PATH, 1, 90000);
    await uploadImageAndWaitForSceneCount(page, IMAGE2_PATH, 2, 90000);

    const items = page.locator('.scene-item');
    await expect(items).toHaveCount(2, { timeout: 30000 });

    // Click the thumbnail side of the row, not the metadata chips in the middle.
    await items.nth(1).click({ position: { x: 60, y: 32 } });

    await expect(items.nth(1)).toHaveClass(/active/, { timeout: 20000 });
  });
});
