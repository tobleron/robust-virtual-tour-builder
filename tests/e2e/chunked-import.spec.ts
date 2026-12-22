import { test, expect, Page } from '@playwright/test';
import path from 'path';
import { setupAIObservability, setupAuthentication } from './ai-helper';

const fixturePath = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour.vt.zip');
// The app clamps a server-advertised chunk size up to its own minimum (256 KiB,
// FileSlicer.normalizeChunkSize), so a tour smaller than that is always one
// chunk. This fixture is the same project with a real 2:1 equirectangular
// photograph (Lythwood Estate terrace) so a two-chunk upload actually happens.
const largeFixturePath = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_large.vt.zip');

async function resetAndOpen(page: Page) {
  await setupAIObservability(page);
  await setupAuthentication(page, 'dev-token');
  await page.goto('/builder');
  await page.evaluate(async () => {
    localStorage.clear();
    sessionStorage.clear();
    const dbs = await window.indexedDB.databases();
    dbs.forEach(db => {
      if (db.name) window.indexedDB.deleteDatabase(db.name);
    });
  });
  await page.reload();
}

async function triggerImport(page: Page, filePath: string = fixturePath) {
  const fileInput = page.locator('#sidebar-project-upload');
  await fileInput.setInputFiles(filePath);
  const startBtn = page.getByRole('button', { name: /Start Building|Close/i }).first();
  try {
    await expect(startBtn).toBeVisible({ timeout: 15000 });
    await startBtn.click();
  } catch {
    // Import may complete without showing summary modal.
  }
}

function successImportResponse(sceneCount = 2) {
  return {
    sessionId: 'chunked-import-session',
    projectData: {
      scenes: Array.from({ length: sceneCount }, (_, i) => ({
        id: `scene_${i}`,
        name: `Scene ${i}`,
        fileName: `image_${i}.jpg`,
        url: 'blob:test',
        fov: 100,
        links: [],
        quality: null,
      })),
      version: 1,
    },
  };
}

test.describe('Chunked Import', () => {
  test('happy path completes chunked import', async ({ page }) => {
    let initCalled = 0;
    let chunkCalled = 0;
    let completeCalled = 0;

    await page.route('**/api/project/import/**', async route => {
      const url = route.request().url();
      if (url.includes('/init')) {
        initCalled += 1;
        await route.fulfill({
          status: 200,
          json: {
            uploadId: 'up-1',
            chunkSizeBytes: 1024 * 1024,
            totalChunks: 1,
            expiresAtEpochMs: Date.now() + 3600000,
          },
        });
      } else if (url.includes('/status')) {
        await route.fulfill({
          status: 200,
          json: { receivedChunks: [], nextExpectedChunk: 0, totalChunks: 1, expiresAtEpochMs: Date.now() + 3600000 },
        });
      } else if (url.includes('/chunk')) {
        chunkCalled += 1;
        await route.fulfill({ status: 200, json: { accepted: true, nextExpectedChunk: 1, receivedCount: 1 } });
      } else if (url.includes('/complete')) {
        completeCalled += 1;
        await route.fulfill({ status: 200, json: successImportResponse(2) });
      } else {
        await route.continue();
      }
    });

    await page.route('**/api/project/*/file/**', async route => {
      const gif = Buffer.from('R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7', 'base64');
      await route.fulfill({ status: 200, contentType: 'image/gif', body: gif });
    });
    await page.route('**/api/telemetry/**', async route => route.fulfill({ status: 200 }));

    await resetAndOpen(page);
    await triggerImport(page);

    await expect(page.locator('.scene-item')).toHaveCount(2, { timeout: 20000 });
    expect(initCalled).toBe(1);
    expect(chunkCalled).toBe(1);
    expect(completeCalled).toBe(1);
  });

  test('resume uploads only missing chunks after interruption', async ({ page }) => {
    let chunkBodies: string[] = [];
    const chunkSize = 262144; // the app's own minimum, so the size is not clamped
    await page.route('**/api/project/import/**', async route => {
      const url = route.request().url();
      if (url.includes('/init')) {
        await route.fulfill({
          status: 200,
          json: { uploadId: 'up-resume', chunkSizeBytes: chunkSize, totalChunks: 3, expiresAtEpochMs: Date.now() + 3600000 },
        });
      } else if (url.includes('/status')) {
        await route.fulfill({
          status: 200,
          json: { receivedChunks: [0, 1], nextExpectedChunk: 2, totalChunks: 3, expiresAtEpochMs: Date.now() + 3600000 },
        });
      } else if (url.includes('/chunk')) {
        const body = route.request().postData() || '';
        chunkBodies.push(body);
        await route.fulfill({ status: 200, json: { accepted: true, nextExpectedChunk: 2, receivedCount: 2 } });
      } else if (url.includes('/complete')) {
        await route.fulfill({ status: 200, json: successImportResponse(2) });
      } else {
        await route.continue();
      }
    });

    await page.route('**/api/project/*/file/**', async route => {
      const gif = Buffer.from('R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7', 'base64');
      await route.fulfill({ status: 200, contentType: 'image/gif', body: gif });
    });
    await page.route('**/api/telemetry/**', async route => route.fulfill({ status: 200 }));

    await resetAndOpen(page);
    await triggerImport(page, largeFixturePath);
    await expect(page.locator('.scene-item')).toHaveCount(2, { timeout: 20000 });

    // Two chunks already landed, so exactly the missing third is sent.
    expect(chunkBodies.length).toBe(1);
    expect(chunkBodies[0]).toContain('name="chunkIndex"');
    expect(chunkBodies[0]).toContain('\r\n2\r\n');
  });

  test('handles 429 backoff during chunk upload and recovers', async ({ page }) => {
    let chunkAttempt = 0;
    await page.route('**/api/project/import/**', async route => {
      const url = route.request().url();
      if (url.includes('/init')) {
        await route.fulfill({
          status: 200,
          json: { uploadId: 'up-429', chunkSizeBytes: 1024 * 1024, totalChunks: 1, expiresAtEpochMs: Date.now() + 3600000 },
        });
      } else if (url.includes('/status')) {
        await route.fulfill({
          status: 200,
          json: { receivedChunks: [], nextExpectedChunk: 0, totalChunks: 1, expiresAtEpochMs: Date.now() + 3600000 },
        });
      } else if (url.includes('/chunk')) {
        chunkAttempt += 1;
        if (chunkAttempt === 1) {
          await route.fulfill({
            status: 429,
            headers: { 'retry-after': '1', 'x-ratelimit-after': '1' },
            json: { message: 'rate limited', retryAfterSec: 1 },
          });
        } else {
          await route.fulfill({ status: 200, json: { accepted: true, nextExpectedChunk: 1, receivedCount: 1 } });
        }
      } else if (url.includes('/complete')) {
        await route.fulfill({ status: 200, json: successImportResponse(2) });
      } else {
        await route.continue();
      }
    });

    await page.route('**/api/project/*/file/**', async route => {
      const gif = Buffer.from('R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7', 'base64');
      await route.fulfill({ status: 200, contentType: 'image/gif', body: gif });
    });
    await page.route('**/api/telemetry/**', async route => route.fulfill({ status: 200 }));

    await resetAndOpen(page);
    await triggerImport(page);
    await expect(page.locator('.scene-item')).toHaveCount(2, { timeout: 30000 });
    expect(chunkAttempt).toBeGreaterThan(1);
  });

  test('aborts chunked import session when upload fails', async ({ page }) => {
    let abortCalled = 0;
    await resetAndOpen(page);

    await page.route('**/api/project/import/**', async route => {
      const url = route.request().url();
      if (url.includes('/init')) {
        await route.fulfill({
          status: 200,
          json: { uploadId: 'up-abort', chunkSizeBytes: 1024 * 1024, totalChunks: 1, expiresAtEpochMs: Date.now() + 3600000 },
        });
      } else if (url.includes('/status')) {
        await route.fulfill({
          status: 200,
          json: { receivedChunks: [], nextExpectedChunk: 0, totalChunks: 1, expiresAtEpochMs: Date.now() + 3600000 },
        });
      } else if (url.includes('/chunk')) {
        await route.fulfill({ status: 500, json: { message: 'chunk failed' } });
      } else if (url.includes('/abort')) {
        abortCalled += 1;
        await route.fulfill({ status: 200, json: { aborted: true } });
      } else {
        await route.continue();
      }
    });

    await page.route('**/api/telemetry/**', async route => route.fulfill({ status: 200 }));

    await triggerImport(page);
    await expect.poll(() => abortCalled, { timeout: 30000 }).toBe(1);
    await expect(page.locator('.scene-item')).toHaveCount(0, { timeout: 10000 });
  });

  test('fails safely on expired or invalid upload session', async ({ page }) => {
    await page.route('**/api/project/import/**', async route => {
      const url = route.request().url();
      if (url.includes('/init')) {
        await route.fulfill({
          status: 200,
          json: { uploadId: 'up-expired', chunkSizeBytes: 1024 * 1024, totalChunks: 1, expiresAtEpochMs: Date.now() - 1000 },
        });
      } else if (url.includes('/status')) {
        await route.fulfill({ status: 404, json: { message: 'invalid upload id' } });
      } else {
        await route.continue();
      }
    });

    await resetAndOpen(page);
    await triggerImport(page);
    await expect(page.locator('.scene-item')).toHaveCount(0, { timeout: 10000 });
  });
});
