import { test, expect } from '@playwright/test';
import path from 'path';
import { loadProjectZipAndWait, renameProject, resetClientState, setupAuthentication, waitForBuilderShellReady } from './e2e-helpers';

const LINKED_ZIP = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_linked.vt.zip');

/**
 * "All changes saved" is a promise that the next change will be sent.
 *
 * The badge and the autosave gate read different things, so a tab could say
 * saved while the gate that decides whether a save can happen was shut, and an
 * edit made in that state was never sent and never flagged. This spec pins the
 * invariant on its own, apart from save-survives-reload: whenever the badge
 * says saved, a rename has to produce a sync. When it fails it prints the gate's
 * own inputs, so the failure names which input was wrong instead of leaving it
 * to be guessed from a count of requests.
 */
test('a badge that says saved means a rename gets sent', async ({ page }) => {
  test.setTimeout(300000);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await waitForBuilderShellReady(page);
  await loadProjectZipAndWait(page, LINKED_ZIP, 90000);

  const badge = page.getByTestId('save-status');
  await expect(badge).toHaveText('All changes saved', { timeout: 30000 });

  await page.reload();
  await waitForBuilderShellReady(page);
  await expect(page.locator('.scene-item')).toHaveCount(2, { timeout: 30000 });

  const bootNote = async () =>
    await page.evaluate(() => (window as any).__BOOTDBG__ ?? null);
  try {
    await expect(badge).toHaveText('All changes saved', { timeout: 30000 });
  } catch (error) {
    throw new Error(
      `After a reload the badge said "${(await badge.textContent()) ?? ''}". ` +
        `Boot note: ${JSON.stringify(await bootNote())}. Original: ${String(error)}`,
    );
  }

  const syncs: string[] = [];
  page.on('request', r => {
    if (r.method() === 'POST' && r.url().includes('/api/project/snapshot/sync')) syncs.push(r.url());
  });
  /* The field is disabled while a project is loading (Sidebar.res:241 passes
     isProjectLoading into disabled), and a disabled input drops keystrokes
     without a word. Typing the moment the badge says saved can land in the
     window where the reload's own load has started and re-disabled the field,
     which is how the rename in this spec once vanished: the field still held the
     project's name, nothing was dirty, and no sync was owed. Wait for the load
     to have settled before typing, so what this spec measures is the save, not
     the load. */
  await expect
    .poll(
      async () =>
        await page.evaluate(() => {
          const g = (window as any).__VTB_SAVE_GATE__;
          const last = Array.isArray(g) && g.length > 0 ? g[g.length - 1] : null;
          return last ? last.isProjectLoading === false : false;
        }),
      { timeout: 60000 },
    )
    .toBe(true);

  const nameInput = page.locator('#project-name-input');
  const before = (await nameInput.inputValue()) || 'tour';
  await renameProject(page, `${before} renamed`);

  const gate = async () =>
    await page.evaluate(() => (window as any).__VTB_SAVE_GATE__?.slice(-3) ?? null);
  try {
    await expect.poll(() => syncs.length, { timeout: 30000 }).toBeGreaterThan(0);
  } catch (error) {
    throw new Error(
      `The badge said "${await badge.textContent()}" and the rename produced no sync. ` +
        `Gate inputs at the end: ${JSON.stringify(await gate())}. ` +
        `Boot note: ${JSON.stringify(await bootNote())}. ` +
        `Field now reads "${await nameInput.inputValue()}". Original: ${String(error)}`,
    );
  }
});
