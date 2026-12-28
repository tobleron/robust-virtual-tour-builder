import { test, expect, Page } from '@playwright/test';
import { setupAuthentication } from './ai-helper';

/**
 * A tour can outlive the panorama file it points at. The room that lost its
 * image used to strand every other room: the first scene load opened a
 * Navigation operation, pannellum never fired load for an image it could not
 * fetch, the operation never closed, and the scene rows ask for the
 * CanNavigate capability, which is false while that operation is open. The
 * active row stayed on the broken room and "Scene transition delayed" sat on
 * screen for the rest of the session.
 *
 * The load path now checks the panorama address before it starts a transition
 * and, when the address fails, loads the blank panorama instead, so the load
 * completes and the operation clears.
 */

// Served from the app root, so the request goes to the server and comes back
// 404: the load fails the way a deleted panorama file does.
const MISSING_PANORAMA = '/images/__missing-panorama__.jpg';
// A committed asset the dev server serves, so the viewer has a real photo.
const PRESENT_PANORAMA = '/images/DemoTour.png';

const scene = (index: number, name: string, file: string) => ({
  id: `scene-${index}`,
  name,
  label: name,
  file,
  hotspots: [],
  quality: { score: 9.0, stats: { avgLuminance: 120 } },
  colorGroup: '1',
});

async function openBuilder(page: Page) {
  await setupAuthentication(page, 'dev-token');
  await page.goto('/builder');
  await page.evaluate(async () => {
    localStorage.clear();
    sessionStorage.clear();
    const dbs = await window.indexedDB.databases();
    dbs.forEach((db) => {
      if (db.name) window.indexedDB.deleteDatabase(db.name);
    });
  });
  await page.reload();
  // The shell, not a scene row: a project with no scenes has no rows, and
  // waiting for one would spend the whole timeout on every run.
  await page.locator('#app-shell').waitFor({ timeout: 60000 });
}

async function loadTour(page: Page, scenes: unknown[], id: string) {
  await page.evaluate(
    async (payload) => {
      await (window as any).__VTB_LOAD_SAVED_PROJECT__(
        payload.id,
        { id: payload.id, tourName: payload.id, scenes: payload.scenes },
        payload.id,
      );
    },
    { scenes, id },
  );
}

const activeRow = (page: Page) => page.locator('.scene-item.active .scene-item-order-chip').first();
const missingCard = (page: Page) => page.getByTestId('viewer-image-missing');

test.describe('a scene whose panorama is gone', () => {
  test('the rest of the tour can still change rooms', async ({ page }) => {
    test.setTimeout(120000);
    await openBuilder(page);
    await loadTour(
      page,
      [scene(0, 'Broken Room', MISSING_PANORAMA), scene(1, 'Second Room', PRESENT_PANORAMA)],
      'missing-room-tour',
    );

    // The broken room is the one on screen, and it says so.
    await expect(missingCard(page)).toBeVisible({ timeout: 40000 });
    await expect(activeRow(page)).toHaveText('1', { timeout: 20000 });

    // The click that used to be refused: the active row has to move.
    await page.locator('.scene-item').nth(1).click();
    await expect(activeRow(page)).toHaveText('2', { timeout: 20000 });

    // And the card belongs to the broken room, not to the tour.
    await expect(missingCard(page)).toHaveCount(0, { timeout: 20000 });
    await expect(page.locator('body')).not.toContainText('Scene transition delayed');
  });

  test('a tour with every panorama present loads and switches without delay', async ({ page }) => {
    test.setTimeout(120000);
    await openBuilder(page);
    await loadTour(
      page,
      [
        scene(0, 'Room One', PRESENT_PANORAMA),
        scene(1, 'Room Two', PRESENT_PANORAMA),
        scene(2, 'Room Three', PRESENT_PANORAMA),
      ],
      'healthy-room-tour',
    );

    await expect(page.locator('.scene-item')).toHaveCount(3, { timeout: 40000 });
    await expect(activeRow(page)).toHaveText('1', { timeout: 20000 });
    await expect(missingCard(page)).toHaveCount(0);

    // The pre-flight check must not hold up a good load: every room still
    // arrives.
    await page.locator('.scene-item').nth(1).click();
    await expect(activeRow(page)).toHaveText('2', { timeout: 20000 });
    await page.locator('.scene-item').nth(2).click();
    await expect(activeRow(page)).toHaveText('3', { timeout: 20000 });

    await expect(page.locator('.pnlm-container canvas').first()).toBeVisible({ timeout: 20000 });
    await expect(page.locator('body')).not.toContainText('Scene transition delayed');
  });
});
