import { test, expect } from '@playwright/test';
import path from 'path';
import { loadProjectZipAndWait, resetClientState, setupAuthentication, waitForBuilderShellReady } from './e2e-helpers';

const LINKED_ZIP = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_linked.vt.zip');

/**
 * A keystroke typed while the page is still loading has to survive the load.
 *
 * Deferred item: "badge truthfulness during load". The badge reads "All changes
 * saved" before the load has put the project's name into the name field, and a
 * person who is already typing when the page appears - which is the normal way
 * to be fast - has their text replaced when the load populates the field, with
 * nothing marked dirty, so the edit is lost the same silent way the save-intent
 * bugs lost edits. The fix is the badge's truthfulness: it must not say saved
 * until the load has finished populating the form, reading the same state the
 * save gate reads rather than the intent flag alone.
 *
 * This spec is the reproduction, and it is deliberately a single synthetic fill
 * in that window rather than the helper the other save specs use: the helper
 * waits for the load and types again, which is right for a spec about saving and
 * hides exactly this. It is expected to fail until the badge item lands; when it
 * goes green, the fix works. Do not delete it or make it wait for the load.
 */
test.fixme(
  'a name typed while the project is still loading is not lost',
  async ({ page }) => {
    test.setTimeout(300000);
    await setupAuthentication(page, 'dev-token');
    await resetClientState(page, { authToken: 'dev-token' });
    await waitForBuilderShellReady(page);
    await loadProjectZipAndWait(page, LINKED_ZIP, 90000);

    const badge = page.getByTestId('save-status');
    await expect(badge).toHaveText('All changes saved', { timeout: 30000 });

    // Reload, and type at the first moment the field exists - before the load
    // has had a chance to fill it in.
    await page.reload();
    const nameInput = page.locator('#project-name-input');
    await nameInput.waitFor({ state: 'attached', timeout: 30000 });
    const typed = 'Typed While Loading';
    await nameInput.fill(typed);

    // Let the load settle. The keystroke has to still be there, and it has to
    // reach the server.
    await expect(page.locator('.scene-item')).toHaveCount(2, { timeout: 30000 });
    await page.waitForTimeout(3000);
    expect(await nameInput.inputValue()).toBe(typed);

    const syncs: string[] = [];
    page.on('request', r => {
      if (r.method() === 'POST' && r.url().includes('/api/project/snapshot/sync')) syncs.push(r.url());
    });
    await page.waitForTimeout(1000);
    await expect
      .poll(() => syncs.length, { timeout: 30000 })
      .toBeGreaterThan(0);
  },
);
