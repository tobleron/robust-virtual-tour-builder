import { test, expect } from '@playwright/test';
import path from 'path';
import { fileURLToPath } from 'url';
import { setupAuthentication } from './ai-helper';
import { loadProjectZipAndWait } from './e2e-helpers';

/* HotspotManager.syncHotspots removes every pannellum hotspot it can find and
   adds none: the add loop under it is commented out and marked deprecated in
   favour of ReactHotspotLayer. It runs whenever isLinking, isTeasing,
   simulation.status or navigationState.navigation changes.

   So the code reads like a nuke that runs after every one of those changes. This
   test pins what a person sees: a scene with hotspots has them, a state change
   that runs the sync happens, and they are still on screen and still clickable
   afterwards. It is written to fail if the nuke reaches the arrows the user
   interacts with, and to pass if it only reaches a layer nobody sees.

   Both renderers mount the same PreviewArrow component and both give it
   id="hs-react-<index>", so the selector is layer-agnostic on purpose. */

test.use({ headless: process.env.E2E_HEADED !== '1' });

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

/* Two scenes with a link each, which is the smallest tour that has a hotspot to
   look at. edge.zip has none at all. */
const LINKED_TOUR = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_linked.vt.zip');

test.describe('Hotspots survive a state change that runs the hotspot sync', () => {
  test('entering link mode leaves the hotspot arrows on screen and clickable', async ({ page }) => {
    test.setTimeout(180000);

    await setupAuthentication(page, 'dev-token');
    /* setupAuthentication only mocks and seeds storage; it does not navigate, and
       loadProjectZipAndWait expects to be on /builder already. Without this the
       page stayed about:blank and the helper waited 90 seconds for a sidebar
       that had never been rendered. */
    await page.goto('/builder');
    await loadProjectZipAndWait(page, LINKED_TOUR);

    const arrows = page.locator('[id^="hs-react-"]');
    await expect(arrows.first()).toBeVisible({ timeout: 60000 });

    const visibleCount = () =>
      arrows.evaluateAll(elements =>
        elements.filter(element => {
          const rect = element.getBoundingClientRect();
          const style = window.getComputedStyle(element);
          return (
            rect.width > 0 &&
            rect.height > 0 &&
            style.visibility !== 'hidden' &&
            style.display !== 'none'
          );
        }).length
      );

    const before = await visibleCount();
    console.log(`[HS-SYNC] visible hotspot arrows before the state change: ${before}`);
    expect(before, 'the fixture has to show at least one hotspot arrow before this test means anything').toBeGreaterThan(0);

    /* isLinking is one of the four inputs the sync effect watches. */
    const addLink = page.locator('#viewer-utility-bar button[aria-label="Add Link"]');
    await addLink.click();
    await page.waitForTimeout(1500);

    const after = await visibleCount();
    console.log(`[HS-SYNC] visible hotspot arrows after entering link mode: ${after}`);
    expect(
      after,
      `hotspot arrows on screen after entering link mode (before: ${before}, after: ${after})`
    ).toBe(before);

    /* Still live, not just still present. In the builder a plain click on an
       arrow opens its action menu; navigation happens when GO is pressed there.
       An earlier version of this test clicked and expected the scene to change,
       which is the exported tour's behaviour, not the builder's - the count
       assertions above are the ones that answer the nuke question. */
    await page.keyboard.press('Escape');
    await page.waitForTimeout(500);

    const activeIndex = () =>
      page.evaluate(() => {
        const state = (window as any).__RE_STATE__;
        return typeof state?.activeIndex === 'number' ? state.activeIndex : -1;
      });

    const indexBefore = await activeIndex();
    await arrows.first().click({ force: true });
    await page.waitForTimeout(1000);
    const go = page.getByRole('button', { name: /^GO$/i }).first();
    await expect(go, 'clicking an arrow opens the hotspot menu with a GO').toBeVisible({
      timeout: 10000,
    });
    await go.click();
    await page.waitForTimeout(4000);
    const indexAfter = await activeIndex();

    console.log(`[HS-SYNC] active index before GO: ${indexBefore}, after GO: ${indexAfter}`);
    expect(
      indexAfter,
      'GO on the hotspot menu has to navigate, which is what "live" means here'
    ).not.toBe(indexBefore);
  });
});
