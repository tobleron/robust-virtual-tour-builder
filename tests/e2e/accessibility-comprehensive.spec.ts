import { test, expect } from '@playwright/test';
import { setupAIObservability } from './ai-helper';
import { createHotspotAtViewerCenter, loadStandardProject, resetClientState, waitForBuilderShellReady, waitForNavigationStabilization, setupAuthentication } from './e2e-helpers';

test.describe('Accessibility Comprehensive', () => {
  test.describe.configure({ timeout: 180000 });

  test.beforeEach(async ({ page }) => {
    await setupAIObservability(page);
    
    // Set up authentication and reset client state
    // This mocks /api/auth/me and sets localStorage token
    await setupAuthentication(page, 'dev-token');
    await resetClientState(page, { authToken: 'dev-token' });

    await waitForBuilderShellReady(page);
    await page.waitForTimeout(500);

    await loadStandardProject(page, 120000);
    await waitForNavigationStabilization(page);
  });

  test('should maintain focus trapping in modals', async ({ page }) => {
    test.setTimeout(180000);

    // The old body opened the dialog inside an `if`, then ran four checks and
    // threw every result away in an empty if/else: it could not fail. The three
    // assertions below are the claim the title makes, and each can fail.
    await createHotspotAtViewerCenter(page);

    const dialog = page.locator('[role="dialog"]').first();
    await expect(dialog).toBeVisible({ timeout: 15000 });

    // Focus starts inside the dialog rather than on the page behind it.
    await expect
      .poll(
        async () => page.evaluate(() => !!document.activeElement?.closest('[role="dialog"]')),
        { timeout: 10000 },
      )
      .toBe(true);

    // Tab stays inside the dialog: ten presses, still trapped.
    for (let i = 0; i < 10; i++) {
      await page.keyboard.press('Tab');
    }
    await expect
      .poll(
        async () => page.evaluate(() => !!document.activeElement?.closest('[role="dialog"]')),
        { timeout: 10000 },
      )
      .toBe(true);

    // Escape closes it.
    await page.keyboard.press('Escape');
    await expect(dialog).toBeHidden({ timeout: 10000 });
  });

  test('should have ARIA live regions for announcements', async ({ page }) => {
    test.setTimeout(180000);

    const liveRegionSelectors = [
      '[aria-live="polite"]',
      '[aria-live="assertive"]',
      '[role="alert"]',
      '[role="status"]',
      '[role="log"]',
    ];

    let liveRegionFound = false;
    for (const selector of liveRegionSelectors) {
      const region = page.locator(selector);
      if (await region.count() > 0) {
        liveRegionFound = true;
        break;
      }
    }

    if (!liveRegionFound) {
    }

    const liveRegionSelector = '[aria-live], [role="alert"], [role="status"], [role="log"]';
    await expect
      .poll(async () => page.locator(liveRegionSelector).count(), { timeout: 60000 })
      .toBeGreaterThan(0);
  });

  test.fixme('should support keyboard shortcuts in exported tours', async ({ page }) => {
    test.setTimeout(180000);

    // Parked, not deleted. The flow this test wanted (click "Export Tour", wait
    // for a download) cannot run: the publish control is aria-label "Publish
    // Tour" plus a modal "Publish" button, and publishing is refused until every
    // room is named. The shortcut it means to check (L toggles looking mode) lives
    // in the exported HTML, which upload-link-export-workflow.spec.ts now has in
    // hand as a real package; the assertion belongs there.
  });

  test.skip('should navigate entire app using keyboard only', async ({ page }) => {
    test.setTimeout(120000);

    
    test.skip(true, 'Keyboard navigation support uncertain');
  });

  test.skip('should announce state changes to screen readers', async ({ page }) => {
    test.setTimeout(60000);

    
    test.skip(true, 'Screen reader announcements uncertain');
  });

  test.skip('should have proper ARIA labels on interactive elements', async ({ page }) => {
    test.setTimeout(60000);

    
    test.skip(true, 'ARIA labels coverage uncertain');
  });

  test.skip('should support high contrast mode', async ({ page }) => {
    test.setTimeout(60000);

    
    test.skip(true, 'High contrast mode not implemented');
  });

  test.skip('should provide skip links for repetitive content', async ({ page }) => {
    test.setTimeout(60000);

    
    test.skip(true, 'Skip links not implemented');
  });

  test.skip('should have proper heading hierarchy', async ({ page }) => {
    test.setTimeout(60000);

    
    test.skip(true, 'Heading hierarchy uncertain');
  });
});
