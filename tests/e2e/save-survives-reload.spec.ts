import { test, expect } from '@playwright/test';
import path from 'path';
import { setupAIObservability } from './ai-helper';
import { loadProjectZipAndWait, renameProject, resetClientState, setupAuthentication, waitForBuilderShellReady } from './e2e-helpers';

const LINKED_ZIP = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_linked.vt.zip');

/**
 * A tour someone opens again has to keep saving itself.
 *
 * Reloading a saved project left the builder interactive, with its scenes on
 * screen, and the autosave effect quiet: no snapshot sync was attempted at all,
 * and the badge sat on "Unsaved changes" for as long as it was watched. An
 * edit made in that state was never sent. This is the leg the save-state spec
 * was missing, because that one imports into a fresh builder and never reloads.
 */
test('a restored project keeps autosaving after a reload', async ({ page }) => {
  test.setTimeout(300000);
  await setupAIObservability(page);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await waitForBuilderShellReady(page);
  await loadProjectZipAndWait(page, LINKED_ZIP, 90000);

  const badge = page.getByTestId('save-status');
  await expect(badge).toHaveText('All changes saved', { timeout: 30000 });

  // Come back to it the way a person does: reload the page.
  await page.reload();
  await waitForBuilderShellReady(page);
  await expect(page.locator('.scene-item')).toHaveCount(2, { timeout: 30000 });

  // A restored project is what the server holds. It is not unsaved work.
  await expect(badge).toHaveText('All changes saved', { timeout: 30000 });

  // Now change something and give autosave its cadence.
  const syncs: string[] = [];
  page.on('request', r => {
    if (r.method() === 'POST' && r.url().includes('/api/project/snapshot/sync')) syncs.push(r.url());
  });
  await renameProject(page, 'Renamed After Reload');

  try {
    await expect
      .poll(() => syncs.length, { timeout: 30000 })
      .toBeGreaterThan(0);
  } catch (error) {
    /* The same two answers the reopen spec asks for: whether the autosave effect
       ever reached the wire, and which bail-out stopped it. */
    const diag = await page.evaluate(() => {
      const w = window as any;
      return {
        gate: (w.__VTB_SAVE_GATE__ || []).slice(-10),
        timer: (w.__VTB_SAVE_TIMER__ || []).slice(-10),
        fieldValue: (document.getElementById('project-name-input') as HTMLInputElement | null)?.value ?? null,
        tourName: w.__RE_STATE__?.tourName ?? null,
        badge: document.querySelector('[data-testid="save-status"]')?.textContent ?? null,
        /* Who touched the save intent and what the name field saw. A rename that
           lands and is then reverted looks identical to one that never landed
           unless these two logs are printed: the intent log shows the markDirty
           and whatever cleared it, the field log shows a project replacement. */
        intent: (w.__VTB_SAVE_INTENT__ || []).slice(-40),
        nameField: (w.__VTB_NAME_FIELD__ || []).slice(-30),
      };
    });
    console.log('RELOAD_SAVE_DIAG ' + JSON.stringify(diag));
    throw error;
  }
  await expect(badge).toHaveText('All changes saved', { timeout: 30000 });
});
