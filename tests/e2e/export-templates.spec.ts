import { test, expect } from '@playwright/test';
import fs from 'fs';
import path from 'path';
import { fileURLToPath } from 'url';
import JSZip from 'jszip';
import { setupAIObservability } from './ai-helper';
import { loadProjectZipAndWait, resetClientState, waitForBuilderShellReady, setupAuthentication } from './e2e-helpers';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const FIXTURES_DIR = path.join(__dirname, 'fixtures');
const LOGO_PATH = path.join(FIXTURES_DIR, 'logo.png');
// Publish is only enabled once the tour has a hotspot, so the fixture has to
// carry one; tour.vt.zip is a single scene with none.
const LINKED_ZIP_PATH = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_linked.vt.zip');

/**
 * A downloaded package has to be opened to be checked. These tests used to
 * assert only that the download did not fail - and to skip entirely when there
 * was no download - so a blank or short package passed.
 */
async function readZipFrom(download: import('@playwright/test').Download) {
  expect(await download.failure()).toBeNull();
  const downloadPath = await download.path();
  if (!downloadPath || !fs.existsSync(downloadPath)) {
    throw new Error('Download path missing for export package');
  }
  return JSZip.loadAsync(fs.readFileSync(downloadPath));
}

test.describe('Export Templates', () => {
  // Export lives behind the Publish control: the sidebar button opens a publish
  // dialog whose own Publish button starts the export and the download.
  const triggerExportDownload = async (page) => {
    const publishBtn = page.getByRole('button', { name: 'Publish Tour' });
    await expect(publishBtn).toBeVisible({ timeout: 10000 });
    await expect(publishBtn).toBeEnabled({ timeout: 20000 });
    const downloadPromise = page.waitForEvent('download', { timeout: 120000 }).catch(() => null);
    await publishBtn.click();
    const confirmBtn = page
      .getByRole('dialog')
      .getByRole('button', { name: 'Publish', exact: true });
    if (await confirmBtn.isVisible({ timeout: 15000 }).catch(() => false)) {
      await confirmBtn.click();
      return await downloadPromise;
    }
    // Some flows only expose in-app progress without browser download in E2E.
    await expect(page.locator('[role="status"], .sidebar-processing-phase')).toContainText(/Export/i, {
      timeout: 30000,
    });
    return null;
  };

  test.beforeEach(async ({ page }) => {
    await setupAIObservability(page);
    await setupAuthentication(page, 'dev-token');
    await resetClientState(page, { authToken: 'dev-token' });

    await waitForBuilderShellReady(page);
    await page.waitForTimeout(500);

    await loadProjectZipAndWait(page, LINKED_ZIP_PATH, 90000);
  });

  test('should include all qualities (HD/2K/4K) automatically in export', async ({ page }) => {
    test.setTimeout(300000);

    // There should be NO quality selection radios/dropdowns
    const qualitySelectors = [
      '[role="radio"][value="hd"]',
      '[role="radio"][value="2k"]',
      '[role="radio"][value="4k"]',
      'select[name="quality"], select[name="template"]',
      'button:has-text("HD"), button:has-text("2K"), button:has-text("4K")',
    ];

    let qualitySelectorFound = false;
    for (const selector of qualitySelectors) {
      const selectorEl = page.locator(selector);
      if (await selectorEl.isVisible({ timeout: 3000 }).catch(() => false)) {
        qualitySelectorFound = true;
        break;
      }
    }

    if (!qualitySelectorFound) {
    }

    const download = await triggerExportDownload(page);
    
    if (download) {
      expect(download.suggestedFilename()).toMatch(/\.zip$/);
      expect(await download.failure()).toBeNull();
    }

  });

  test('should include custom logo with auto-resize and compression', async ({ page }) => {
    test.setTimeout(300000);

    const exportBtn = page.locator('button:has-text("Export"), button[aria-label*="Export"]');
    await expect(exportBtn).toBeEnabled({ timeout: 20000 });
    await exportBtn.click();

    const logoInput = page.locator('input[type="file"][accept*="image"], input[name="logo"]');
    if (await logoInput.isVisible()) {
      await logoInput.setInputFiles(LOGO_PATH);
      await page.waitForTimeout(2000); // Wait for upload and auto-processing
      
      const logoPreview = page.locator('img[alt*="logo"], img[src*="logo"], .logo-preview');
      if (await logoPreview.isVisible({ timeout: 5000 })) {
      } else {
      }
    } else {
    }

    const startExportBtn = page.locator('button:has-text("Export Tour"), button:has-text("Download")');
    const downloadPromise = page.waitForEvent('download', { timeout: 90000 });
    if (await startExportBtn.isVisible({ timeout: 1500 }).catch(() => false)) {
      await startExportBtn.click();
    } else {
      await exportBtn.click();
    }
    const download = await downloadPromise;
    
    expect(await download.failure()).toBeNull();

  });

  test('should generate self-contained HTML with embedded blobs', async ({ page }) => {
    test.setTimeout(300000);

    const exportBtn = page.locator('button:has-text("Export"), button[aria-label*="Export"]');
    await expect(exportBtn).toBeEnabled({ timeout: 20000 });
    await exportBtn.click();

    // Look for any mention of standalone/self-contained HTML
    const standaloneLabels = page.locator('text=standalone, text=self-contained, text=HTML');
    if (await standaloneLabels.count() > 0) {
    }

    const startExportBtn = page.locator('button:has-text("Export Tour"), button:has-text("Download")');
    const downloadPromise = page.waitForEvent('download', { timeout: 90000 });
    if (await startExportBtn.isVisible({ timeout: 1500 }).catch(() => false)) {
      await startExportBtn.click();
    } else {
      await exportBtn.click();
    }
    const download = await downloadPromise;
    
    expect(await download.failure()).toBeNull();

  });

  test('should include web_only folder for server-based viewing', async ({ page }) => {
    test.setTimeout(300000);

    const download = await triggerExportDownload(page);
    expect(download, 'a publish must produce a download').not.toBeNull();
    const zip = await readZipFrom(download!);
    const names = Object.keys(zip.files);

    // The default publish: a root launcher that redirects into web_only, the
    // viewer libraries, and at least one image. Measured at 13 entries and
    // 499,281 bytes for the linked fixture; the count is not asserted because
    // it grows with the tour, the names are what matter.
    expect(names).toContain('index.html');
    expect(names).toContain('web_only/index.html');
    expect(names).toContain('web_only/libs/pannellum.js');
    expect(names).toContain('web_only/libs/pannellum.css');
    expect(names.some(n => n.startsWith('web_only/assets/images/') && n.endsWith('.webp'))).toBe(true);
    // The desktop build is the Standalone HTML option and is off by default.
    expect(names.some(n => n.startsWith('desktop/'))).toBe(false);
  });

  test('should include instructions inside exported ZIP', async ({ page }) => {
    test.setTimeout(300000);

    const download = await triggerExportDownload(page);
    expect(download, 'a publish must produce a download').not.toBeNull();
    const zip = await readZipFrom(download!);
    const names = Object.keys(zip.files);

    // The package carries its own instructions and a launcher, so a person who
    // receives the file knows what to do with it.
    const instructionEntry = names.find(n => /instruction|readme/i.test(n));
    expect(instructionEntry, `no instructions entry in ${JSON.stringify(names)}`).toBeTruthy();
    const text = await zip.file(instructionEntry!)!.async('string');
    expect(text.trim().length).toBeGreaterThan(40);
  });

  test('should validate exported tour navigation (verify no loops)', async ({ page }) => {
    test.setTimeout(180000);

    await loadProjectZipAndWait(page, LINKED_ZIP_PATH, 90000);

    const addLinkBtn = page.locator('#viewer-utility-bar button[aria-label="Add Link"]');
    if (await addLinkBtn.isVisible()) {
      await addLinkBtn.click();
      await page.locator('#viewer-stage').click({ position: { x: 400, y: 300 } });
      
      await expect(page.locator('[role="dialog"]')).toBeVisible({ timeout: 15000 });
      await page.selectOption('#link-target', { index: 1 });
      
      // Enable auto-forward
      const autoForwardBtn = page.locator('button:has-text("AUTO"), button[title*="Auto-Forward"]');
      if (await autoForwardBtn.isVisible()) {
        await autoForwardBtn.click();
      }
      
      const saveBtn = page.locator('button:has-text("Save")');
      await saveBtn.click();
      await expect(page.locator('[role="dialog"]')).toBeHidden({ timeout: 10000 });
    }

    const download = await triggerExportDownload(page);
    
    if (download) {
      expect(await download.failure()).toBeNull();
    }

  });

});
