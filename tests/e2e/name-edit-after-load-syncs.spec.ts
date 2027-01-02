import { test, expect } from '@playwright/test';
import path from 'path';
import { loadProjectZipAndWait, resetClientState, setupAuthentication, waitForBuilderShellReady } from './e2e-helpers';

const LINKED_ZIP = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_linked.vt.zip');

/**
 * A name typed once the project has arrived must be saved.
 *
 * load-window-keystrokes covers the other half of this: a name typed while the
 * project is still loading must not be silently lost, and the field is now closed
 * for the whole load so it cannot take one. That leaves the ordinary path
 * unguarded - and it is the path a person actually uses: the tour opens, they
 * rename it, and the rename has to reach the server. Closing a field to fix a
 * loss bug is only correct if the field still works the moment it opens.
 */
test('a name typed after the project has loaded is saved', async ({ page }) => {
  test.setTimeout(180000);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await waitForBuilderShellReady(page);
  await loadProjectZipAndWait(page, LINKED_ZIP, 90000);

  const nameInput = page.locator('#project-name-input');
  await expect(nameInput).toBeEnabled({ timeout: 60000 });

  /* Registered before the typing: the app takes the name on blur, a moment after
     the fill, so a listener attached afterwards misses the request it is waiting
     for. That mistake made load-window-keystrokes read zero syncs for a save that
     had happened. */
  const syncs: string[] = [];
  page.on('request', r => {
    if (r.method() === 'POST' && r.url().includes('/api/project/snapshot/sync')) syncs.push(r.url());
  });

  const renamed = 'Renamed After Load';
  await nameInput.fill(renamed);
  await nameInput.blur();

  await expect(nameInput).toHaveValue(renamed);
  await expect.poll(() => syncs.length, { timeout: 30000 }).toBeGreaterThan(0);

  /* The field and the project have to agree. A field that shows the new name
     while the project still holds the old one is the silent loss this pair of
     specs exists for, in its quietest form. */
  await expect
    .poll(async () => {
      const state = await page.evaluate(() => (window as any).__RE_STATE__);
      return state?.tourName ?? null;
    }, { timeout: 15000 })
    .toBe(renamed);
});

/**
 * The reopen path, which is the one most people use and the one that broke: the
 * builder reopens the project it had open (a reload, or /builder with a projectId)
 * and the name field has to open with it. A field that stays closed after the
 * project arrives still "refuses typing" and would satisfy the load-window spec,
 * so this asserts the field opens, that a rename made there reaches the server,
 * and that it is still there after another reload.
 */
test('a rename on the reopened project saves and survives a reload', async ({ page }) => {
  test.setTimeout(240000);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await waitForBuilderShellReady(page);
  await loadProjectZipAndWait(page, LINKED_ZIP, 90000);

  const nameInput = page.locator('#project-name-input');
  await expect(nameInput).toBeEnabled({ timeout: 30000 });

  await page.reload();
  await expect(page.locator('.scene-item').first()).toBeVisible({ timeout: 90000 });
  await expect(nameInput).toBeEnabled({ timeout: 30000 });

  const renamed = 'Renamed On Reopen';
  /* A response count could not tell the three ways this fails apart: no request at
     all (the rename never reached the save), a request that did not carry the name
     (the save ran over the old copy), and a request with the name that the server
     refused. The payload is what the person's rename looks like on the wire, so the
     payload is what this waits for. */
  const syncRequests: { url: string; hasName: boolean }[] = [];
  const syncResponses: number[] = [];
  page.on('request', r => {
    if (r.method() === 'POST' && r.url().includes('/api/project/snapshot/sync')) {
      syncRequests.push({ url: r.url(), hasName: (r.postData() ?? '').includes(renamed) });
    }
  });
  page.on('response', r => {
    if (r.request().method() === 'POST' && r.url().includes('/api/project/snapshot/sync')) syncResponses.push(r.status());
  });

  await nameInput.fill(renamed);
  await nameInput.blur();

  try {
    await expect
      .poll(() => syncRequests.length, { timeout: 30000 })
      .toBeGreaterThan(0);
  } catch (error) {
    /* No request at all, so the question is what stopped the save before the wire.
       AppAutosave records the gate's inputs on every run (__VTB_SAVE_GATE__) and
       what the timer saw when the send was due (__VTB_SAVE_TIMER__). One of those
       two answers whether the effect ever ran, and which of the three bail-outs
       stopped it: a sync still in flight, no active scenes, or not dirty. */
    const diag = await page.evaluate(() => {
      const w = window as any;
      return {
        gate: (w.__VTB_SAVE_GATE__ || []).slice(-10),
        timer: (w.__VTB_SAVE_TIMER__ || []).slice(-10),
        nameField: (w.__VTB_NAME_FIELD__ || []).slice(-20),
        fieldValue: (document.getElementById('project-name-input') as HTMLInputElement | null)?.value ?? null,
        tourName: w.__RE_STATE__?.tourName ?? null,
        /* Every SaveIntent transition with the name of the caller, in order:
           this is the one that says who cleared the flag, not just that it was
           clear when the send came due. */
        intent: (w.__VTB_SAVE_INTENT__ || []).slice(-40),
      };
    });
    console.log('REOPEN_SYNC_DIAG ' + JSON.stringify(diag));
    throw error;
  }
  expect(
    syncRequests.some(request => request.hasName),
    `a sync was sent but none carried the rename: ${JSON.stringify(syncRequests)}`,
  ).toBe(true);
  expect(syncResponses[0], `sync responses: ${JSON.stringify(syncResponses)}`).toBe(200);

  /* Read the trace before the reload as well: the page's own copy dies with the
     navigation, and sessionStorage carries it across. */
  const traceBeforeReload = await page.evaluate(() =>
    (window as any).__VTB_SAVE_INTENT__ || [],
  );
  console.log('REOPEN_SYNC_TRACE_PRERELOAD ' + JSON.stringify(traceBeforeReload.slice(-40)));

  await page.reload();
  await expect(page.locator('.scene-item').first()).toBeVisible({ timeout: 90000 });
  await expect(nameInput).toBeEnabled({ timeout: 30000 });
  await expect(nameInput).toHaveValue(renamed);

  /* Print the trace on the way through, not only on a red. A green run that took
     the same path says what a healthy sequence looks like, which is what tells a
     red apart from it. */
  const trace = await page.evaluate(() => {
    const w = window as any;
    try {
      return JSON.parse(sessionStorage.getItem('vtb.saveIntentLog') || '[]');
    } catch {
      return w.__VTB_SAVE_INTENT__ || [];
    }
  });
  console.log('REOPEN_SYNC_TRACE ' + JSON.stringify(trace.slice(-60)));
});
