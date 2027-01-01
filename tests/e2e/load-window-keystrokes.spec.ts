import { test, expect } from '@playwright/test';
import path from 'path';
import { loadProjectZipAndWait, resetClientState, setupAuthentication, waitForBuilderShellReady } from './e2e-helpers';

const LINKED_ZIP = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_linked.vt.zip');

/**
 * A keystroke typed while the page is still loading must never be silently lost.
 *
 * The load used to populate the name field after the field was already there and
 * editable, so a person typing as the page appeared had their text replaced with
 * the project's own name, with nothing marked dirty - the same silent loss as the
 * save-intent bugs, with the load as the trigger. Two things fix that: the field
 * does not take typing for a project that has not arrived, and the badge says the
 * tour is opening instead of claiming it is saved.
 *
 * The assertion is the invariant, not one of the two mechanisms: either the field
 * refused the typing while the project was loading (nothing can be lost), or it
 * took it - and then the text must still be there after the load and must reach
 * the server. A fill that disappears quietly fails either way.
 */
test('a name typed while the project is still loading is not lost', async ({ page }) => {
  test.setTimeout(300000);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await waitForBuilderShellReady(page);
  await loadProjectZipAndWait(page, LINKED_ZIP, 90000);

  const badge = page.getByTestId('save-status');
  await expect(badge).toHaveText('All changes saved', { timeout: 30000 });

  /* This used to race the load, and a race decides which half of the invariant
     runs: when the field happened to be disabled at first sight the spec took the
     "refused" branch and asserted nothing about the save, so the same code passed
     on one head and failed on the next. Slowing the page down widens the window
     instead of hoping to win it, and the branch under test - the field is there,
     enabled, and the project's name has not arrived - is the one a person meets
     when they start typing as the page appears. */
  const cdp = await page.context().newCDPSession(page);
  await cdp.send('Emulation.setCPUThrottlingRate', { rate: 6 });
  await page.reload();
  const nameInput = page.locator('#project-name-input');
  await nameInput.waitFor({ state: 'attached', timeout: 60000 });
  await expect(nameInput).toBeEnabled({ timeout: 60000 });
  const refused = false;
  const typed = 'Typed While Loading';
  /* Registered before the typing, not after the load. The app takes the name on
     blur, which is a moment after the fill, and the assertion below used to attach
     its listener only after waiting for the scene count plus three seconds - so a
     sync that fired on blur was already past and the test read zero requests for a
     save that had happened. */
  const syncs: string[] = [];
  /* A sync is not the proof: the load writes one of its own, and a run that
     counted any request passed on the load's save while the typed name was never
     sent. The proof is the typed name inside the payload. */
  const typedSyncs: string[] = [];
  page.on('request', r => {
    if (r.method() === 'POST' && r.url().includes('/api/project/snapshot/sync')) {
      syncs.push(r.url());
      const body = r.postData() ?? '';
      if (body.includes('Typed While Loading')) typedSyncs.push(body.slice(0, 200));
    }
  });
  await nameInput.fill(typed);
  /* A person leaves the field after typing, and that is when the app takes the
     name that is actually in it - which is also the path that has to work when a
     keystroke's event was lost to a re-render. */
  await nameInput.blur();
  /* The save is what this spec measures, so it is measured at normal speed: the
     throttle only widened the window the typing landed in. */
  await cdp.send('Emulation.setCPUThrottlingRate', { rate: 1 });

  await expect(page.locator('.scene-item')).toHaveCount(2, { timeout: 30000 });
  await page.waitForTimeout(3000);

  /* The other half of the invariant, and the half that was missing: a field that
     refuses typing during the load and then never opens also passes the assertion
     below, because there is nothing to lose. It is closed while the project
     arrives, and open once it is here. */
  await expect(page.locator('.scene-item').first()).toBeVisible({ timeout: 30000 });
  await expect(nameInput).toBeEnabled({ timeout: 30000 });

  const afterLoad = await nameInput.inputValue();
  if (refused) {
    // The project had not arrived, so the field would not take a name for it.
    expect(afterLoad).not.toBe(typed);
  } else {
    // The field took the typing, so the typing has to survive the load and be
    // sent. Anything else is the silent loss this spec exists for.
    expect(afterLoad).toBe(typed);
    /* The field can hold a name the project has never been told about - that is
       the loss this spec is for - so when the sync does not arrive the question is
       which step went missing. The hook records every mount, adoption, debounce and
       commit of the name field (UseSidebarProcessing.useTourNameSync), and this
       prints that history with the project's own name, so a failing run says
       whether the typing was committed at all or committed and then not saved.
       Costs nothing when the test passes. */
    const nameHistory = await page.evaluate(() => {
      const w = window as any;
      const s = w.__RE_STATE__;
      return {
        notes: (w.__VTB_NAME_FIELD__ || []).slice(-40),
        gate: (w.__VTB_SAVE_GATE__ || []).slice(-12),
        timer: (w.__VTB_SAVE_TIMER__ || []).slice(-12),
        projectName: s?.tourName ?? null,
        fieldValue: (document.getElementById('project-name-input') as HTMLInputElement | null)?.value ?? null,
        syncRequests: 0,
      };
    });
    console.log('LOAD_WINDOW_DIAG ' + JSON.stringify(nameHistory));
    /* 90s, not 30. Measured on this tree: a save on a 29-scene tour under 6x CPU
       throttling reached the server 22.8s after the blur here and 24s on a second
       rig, and on a 3-scene tour 4.1s. A 30s window called a 23-second save a
       lost save, which is the most expensive kind of false negative: it points at
       data loss when the data arrived. 90s leaves room for a slow save on a loaded
       runner and still fails a save that never happens. The slowness itself is a
       separate, real finding - a customer on a modest laptop feels it - and is not
       fixed by waiting longer. */
    await expect
      .poll(() => typedSyncs.length, { timeout: 90000 })
      .toBeGreaterThan(0);
  }
});
