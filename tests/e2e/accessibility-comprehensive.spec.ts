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


  test('should navigate the builder using the keyboard alone', async ({ page }) => {
    test.setTimeout(120000);

    // Walks the tab order from the top of the builder and records what receives
    // focus. Two things are asserted, and both can fail: focus actually reaches
    // the sidebar's controls, and every button it lands on has an accessible name.
    // A control that is reachable but nameless is invisible to a screen reader,
    // which is the failure this test exists to catch.
    const focused: { tag: string; name: string }[] = [];
    for (let i = 0; i < 25; i++) {
      await page.keyboard.press('Tab');
      focused.push(
        await page.evaluate(() => {
          const el = document.activeElement as HTMLElement | null;
          const name = (
            el?.getAttribute('aria-label') ??
            el?.getAttribute('title') ??
            el?.textContent ??
            ''
          ).trim();
          return { tag: el?.tagName ?? '', name };
        }),
      );
    }

    const controls = focused.filter(entry => entry.tag === 'BUTTON' || entry.tag === 'A');
    // The sidebar alone carries New, Save, Load, Settings and Publish, so a
    // keyboard user must reach several controls, not one.
    expect(controls.length).toBeGreaterThan(4);
    expect(controls.filter(entry => entry.name.length === 0)).toEqual([]);
  });

  test('should not skip heading levels', async ({ page }) => {
    test.setTimeout(120000);

    // Levels are read from the DOM, in document order, from the headings that are
    // actually rendered - not assumed from component names.
    const readOutline = () =>
      page.evaluate(() => {
        const visible = (el: Element) => el.getClientRects().length > 0;
        const all = Array.from(document.querySelectorAll('h1,h2,h3,h4,h5,h6')).filter(visible);
        // ErrorFallbackUI replaces the whole page and keeps its own h1, which is
        // correct, so it is excluded from the single-h1 rule rather than counted
        // as a second one.
        const fallback = all.filter(el => el.classList.contains('error-fallback-title'));
        const pageHeadings = all.filter(el => !fallback.includes(el));
        return {
          levels: pageHeadings.map(el => Number(el.tagName[1])),
          fallbackH1: fallback.length,
        };
      });

    const builder = await readOutline();
    expect(builder.levels.length).toBeGreaterThan(0);
    // One h1 for the page (the sidebar brand), and no step down that skips a
    // level: an outline of 1, 2, 3 is fine; 1, 3 is not.
    expect(builder.levels.filter(level => level === 1)).toHaveLength(1);
    for (let i = 1; i < builder.levels.length; i++) {
      expect(
        builder.levels[i] - builder.levels[i - 1],
        `heading ${i} jumps from h${builder.levels[i - 1]} to h${builder.levels[i]}`,
      ).toBeLessThanOrEqual(1);
    }

    // The same holds with a dialog open: its title is a heading too, and the old
    // outline went from the brand's h1 straight to the dialog's h3.
    await createHotspotAtViewerCenter(page);
    await expect(page.locator('[role="dialog"]').first()).toBeVisible({ timeout: 15000 });
    const withDialog = await readOutline();
    for (let i = 1; i < withDialog.levels.length; i++) {
      expect(
        withDialog.levels[i] - withDialog.levels[i - 1],
        `with a dialog open, heading ${i} jumps from h${withDialog.levels[i - 1]} to h${withDialog.levels[i]}`,
      ).toBeLessThanOrEqual(1);
    }
  });

  test.skip('should announce state changes to screen readers', async ({ page }) => {
    test.setTimeout(60000);

    
    test.skip(true, 'Screen reader announcements uncertain');
  });

  test.skip('should have proper ARIA labels on interactive elements', async ({ page }) => {
    test.setTimeout(60000);

    
    test.skip(true, 'ARIA labels coverage uncertain');
  });



  test.skip('should have proper heading hierarchy', async ({ page }) => {
    test.setTimeout(60000);

    
    test.skip(true, 'Heading hierarchy uncertain');
  });
});
