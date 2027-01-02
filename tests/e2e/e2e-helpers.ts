import { expect, Page, test } from '@playwright/test';
import fs from 'node:fs';
import path from 'node:path';
import type { Locator } from '@playwright/test';

const BACKEND_HEALTH_URL = process.env.E2E_BACKEND_HEALTH_URL ?? 'http://127.0.0.1:8080/health';
/* The in-page probe has to go through the origin the app itself uses. A fetch
   from the page to the backend's own port is cross-origin: the request reaches
   the server (one failing run logged 600 of them) and the browser then refuses
   to hand the response to the page without CORS for that origin, so the loop
   spins out its whole budget while the server is answering 200. The dev server
   proxies /health to the backend, which is the same path the app takes. */
const PAGE_HEALTH_URL = process.env.E2E_PAGE_HEALTH_URL ?? '/health';
const STANDARD_PROJECT_ZIP =
  process.env.E2E_STANDARD_PROJECT_ZIP ??
  path.resolve(process.cwd(), 'tests/e2e/fixtures/tour.vt.zip');

/**
 * Sets up authentication for E2E tests.
 * This mocks the auth session endpoint and sets localStorage token.
 */
export async function setupAuthentication(page: Page, token = 'dev-token') {
  // Mock the auth session endpoint to return authenticated status
  await page.route('**/api/auth/me', async (route) => {
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({
        authenticated: true,
        user: {
          id: 'e2e-test-user',
          email: 'test@e2e.local',
          name: 'E2E Test User',
        },
      }),
    });
  });

  // Set auth token in localStorage and cookie before navigation
  await page.addInitScript((authToken) => {
    window.localStorage.setItem('auth_token', authToken);
    document.cookie = `auth_token=${authToken}; path=/; SameSite=Strict`;
  }, token);
}

/**
 * Resets client state (storage, caches, service workers).
 * Options:
 * - preserveAuthToken: Keep existing auth token across reset (default: false)
 * - authToken: Set a new auth token before navigation (will be preserved)
 * - gotoUrl: Navigate to this URL instead of /builder (default: '/builder')
 */
export async function resetClientState(
  page: Page,
  options?: {
    preserveAuthToken?: boolean;
    authToken?: string;
    gotoUrl?: string;
  },
) {
  const preserveAuthToken = options?.preserveAuthToken ?? false;
  const authToken = options?.authToken;
  const gotoUrl = options?.gotoUrl ?? '/builder';

  // Set auth token if provided
  if (authToken) {
    await page.addInitScript((token) => {
      window.localStorage.setItem('auth_token', token);
      document.cookie = `auth_token=${token}; path=/; SameSite=Strict`;
    }, authToken);
  }

  await page.goto(gotoUrl);
  await page.evaluate(async (preserveAuth) => {
    if ('serviceWorker' in navigator) {
      const regs = await navigator.serviceWorker.getRegistrations();
      await Promise.all(regs.map((reg) => reg.unregister()));
    }
    if ('caches' in window) {
      const keys = await caches.keys();
      await Promise.all(keys.map((key) => caches.delete(key)));
    }

    // Preserve auth token if requested
    const authToken = preserveAuth ? localStorage.getItem('auth_token') : null;

    localStorage.clear();
    sessionStorage.clear();

    if (preserveAuth && authToken) {
      localStorage.setItem('auth_token', authToken);
    }

    const dbs = await window.indexedDB.databases();
    await Promise.all(
      dbs
        .filter((db) => !!db.name)
        .map(
          (db) =>
            new Promise<void>((resolve) => {
              const req = window.indexedDB.deleteDatabase(db.name!);
              req.onsuccess = () => resolve();
              req.onerror = () => resolve();
              req.onblocked = () => resolve();
            }),
        ),
    );
  }, preserveAuthToken);
  await page.reload();
}

/**
 * Can this runner render a panorama at all?
 *
 * Shard 7 failed teaser-advanced:87 on two heads with the same signature, and
 * the log said why: `The image is too big; it's 515px wide, but this device's
 * maximum supported size is 0px`. A WebGL context whose MAX_TEXTURE_SIZE is 0
 * rejects every panorama, so the scene never loads, the viewer never reports
 * ready, and a spec that waits for frames can only report a stall. The spec was
 * measuring a dead renderer, and nothing in the harness had checked that the
 * runner could render before it measured rendering.
 *
 * This is that check. It runs in the page, before the work, and skips the test
 * with the measured value when the runner cannot render. On a healthy runner it
 * returns and the test runs for real, which is the difference between a spec
 * switched off everywhere and a spec that reports a broken rig as a broken rig.
 */
export async function skipUnlessRenderable(page: Page): Promise<void> {
  const probe = await page.evaluate(() => {
    const canvas = document.createElement('canvas');
    const gl = (canvas.getContext('webgl2') ?? canvas.getContext('webgl')) as WebGLRenderingContext | null;
    if (!gl) return { renderable: false, reason: 'no WebGL context' };
    const maxTexture = gl.getParameter(gl.MAX_TEXTURE_SIZE) as number;
    const maxRenderbuffer = gl.getParameter(gl.MAX_RENDERBUFFER_SIZE) as number;
    /* A context can exist and still draw nothing, so the probe draws one pixel
       and reads it back. This is what tells a rig that cannot render apart from
       an app that will not. */
    const target = document.createElement('canvas');
    target.width = 4;
    target.height = 4;
    const drawGl = (target.getContext('webgl2') ?? target.getContext('webgl')) as WebGLRenderingContext | null;
    let drew = false;
    if (drawGl) {
      drawGl.clearColor(1, 0, 0, 1);
      drawGl.clear(drawGl.COLOR_BUFFER_BIT);
      const pixel = new Uint8Array(4);
      drawGl.readPixels(0, 0, 1, 1, drawGl.RGBA, drawGl.UNSIGNED_BYTE, pixel);
      drew = pixel[0] > 0;
    }
    /* Release both probe contexts: the app needs its own, and a leaked context
       per test is how a suite runs out of them. */
    gl.getExtension('WEBGL_lose_context')?.loseContext();
    drawGl?.getExtension('WEBGL_lose_context')?.loseContext();
    return {
      renderable: maxTexture >= 4096 && maxRenderbuffer >= 4096 && drew,
      reason: `MAX_TEXTURE_SIZE=${maxTexture} MAX_RENDERBUFFER_SIZE=${maxRenderbuffer} drewAPixel=${drew}`,
    };
  });
  test.skip(
    !probe.renderable,
    `this runner cannot render: ${probe.reason} - a panorama cannot load, so nothing here measures the app`,
  );
}

export async function waitForBuilderShellReady(page: Page, timeoutMs = 30000) {
  const startTime = Date.now();
  const halfTimeout = timeoutMs / 2;

  // Wait for backend to be ready first
  await waitForBackendReady(page, timeoutMs);

  // Check if we're on the correct route
  const currentUrl = page.url();
  if (!currentUrl.includes('/builder')) {
    console.log(`[E2E] Warning: Not on /builder route, current URL: ${currentUrl}`);
  }

  // Wait for sidebar element first (parent container)
  try {
    await expect(page.locator('#sidebar')).toBeVisible({ timeout: timeoutMs });
  } catch (error) {
    const currentUrl = page.url();
    const pageTitle = await page.title().catch(() => 'unknown');
    throw new Error(
      `Sidebar not found within ${timeoutMs}ms. ` +
        `Current URL: ${currentUrl}, Page title: ${pageTitle}. ` +
        `This may indicate authentication redirect or initialization failure.`,
    );
  }

  // Wait for upload elements with intermediate debugging
  try {
    await expect(page.locator('#sidebar-project-upload')).toHaveCount(1, { timeout: halfTimeout });
  } catch (firstError) {
    const elapsed = Date.now() - startTime;
    const sidebarContent = await page.locator('#sidebar').innerHTML().catch(() => 'not accessible');
    console.log(
      `[E2E] #sidebar-project-upload not found after ${elapsed}ms. Sidebar content length: ${sidebarContent.length}`,
    );

    // Check if we might be on a different route (like /signin)
    const currentUrl = page.url();
    if (currentUrl.includes('/signin')) {
      throw new Error(
        `Redirected to signin page. Authentication not properly set up. Current URL: ${currentUrl}`,
      );
    }

    // Retry with remaining timeout
    const remainingTimeout = timeoutMs - elapsed;
    if (remainingTimeout > 5000) {
      await expect(page.locator('#sidebar-project-upload')).toHaveCount(1, {
        timeout: remainingTimeout,
      });
    } else {
      throw firstError;
    }
  }

  await expect(page.locator('#sidebar-image-upload')).toHaveCount(1, { timeout: timeoutMs / 2 });

  const totalTime = Date.now() - startTime;
  console.log(`[E2E] Builder shell ready in ${totalTime}ms`);
}

export function sceneItems(page: Page): Locator {
  return page.locator('.scene-item, button[aria-label^="Select scene "]');
}

export function sceneItem(page: Page, index: number): Locator {
  return sceneItems(page).nth(index);
}

export function imageUploadInput(page: Page) {
  return page.locator('#sidebar-image-upload');
}

export async function clickStartBuildingIfVisible(page: Page, timeoutMs = 90000) {
  const startBtn = page.getByRole('button', { name: /Start Building|Close|Continue/i }).first();
  try {
    await startBtn.waitFor({ state: 'visible', timeout: Math.min(timeoutMs, 15000) });
    await startBtn.click();
  } catch {
    // Some flows auto-complete without showing the summary modal.
  }
}

async function waitForProjectHydration(page: Page, timeoutMs = 90000) {
  const deadline = Date.now() + timeoutMs;
  const actionBtn = page.getByRole('button', { name: /Start Building|Close|Continue/i }).first();

  while (Date.now() < deadline) {
    const visible = await actionBtn.isVisible().catch(() => false);
    if (visible) {
      const enabled = await actionBtn.isEnabled().catch(() => false);
      if (enabled) {
        await actionBtn.click().catch(() => undefined);
      }
    }

    const sceneCount = await sceneItems(page).count().catch(() => 0);
    if (sceneCount >= 1) return;
    await page.waitForTimeout(300);
  }

  const statusText = await page
    .locator('.processing-status, [role="status"]')
    .allTextContents()
    .catch(() => []);
  throw new Error(`Project hydration timeout. Scene count remained 0. Status: ${statusText.join(' | ')}`);
}

export async function waitForSidebarInteractive(page: Page, timeoutMs = 90000) {
  const newButton = page.getByRole('button', { name: 'New' });
  const modalActionButton = page.getByRole('button', { name: /Start Building|Close|Continue/i }).first();
  const deadline = Date.now() + timeoutMs;

  while (Date.now() < deadline) {
    const modalVisible = await modalActionButton.isVisible().catch(() => false);
    if (modalVisible) {
      const modalEnabled = await modalActionButton.isEnabled().catch(() => false);
      if (modalEnabled) {
        await modalActionButton.click();
      }
    }

    const lockOverlay = page.locator('.interaction-lock-overlay');
    if ((await lockOverlay.count()) > 0) {
      await lockOverlay.first().waitFor({ state: 'hidden', timeout: 3000 }).catch(() => undefined);
    }

    const isReady = await newButton.isEnabled().catch(() => false);
    if (isReady) return;
    await page.waitForTimeout(250);
  }

  throw new Error(`Sidebar did not become interactive within ${timeoutMs}ms`);
}

export async function waitForBackendReady(page: Page, timeoutMs = 90000) {
  const deadline = Date.now() + timeoutMs;
  /* Kept so the failure names its cause. "Did not become healthy" has cost two
     runs already: the server was answering the whole time and the page was not
     allowed to read the answer. */
  let lastServer = 'no attempt';
  let lastBrowser = 'no attempt';
  while (Date.now() < deadline) {
    const serverOk = await page.request
      .get(BACKEND_HEALTH_URL)
      .then(async (res) => {
        const body = await res.text().catch(() => '');
        lastServer = `${res.status()} ${body.slice(0, 120)}`;
        if (!res.ok()) return false;
        try {
          return JSON.parse(body)?.status === 'ok';
        } catch {
          return false;
        }
      })
      .catch((error) => {
        lastServer = `request failed: ${error}`;
        return false;
      });

    /* Before the first navigation the page is about:blank and a relative URL
       has no origin to resolve against: "Failed to parse URL from /health". That
       is not a readiness signal, so the in-page probe only runs once there is a
       document to run it from. */
    const pageHasOrigin = page.url().startsWith('http');
    const browserOk = !pageHasOrigin
      ? true
      : await page
      .evaluate(async (healthUrl) => {
        try {
          const res = await fetch(healthUrl, { method: 'GET' });
          const body = await res.text();
          return { ok: res.ok, status: res.status, body: body.slice(0, 120) };
        } catch (error) {
          return { ok: false, status: 0, body: `fetch threw: ${error}` };
        }
      }, PAGE_HEALTH_URL)
      .then((result: any) => {
        lastBrowser = `${result.status} ${result.body}`;
        if (!result.ok) return false;
        try {
          return JSON.parse(result.body)?.status === 'ok';
        } catch {
          return false;
        }
      })
      .catch((error) => {
        lastBrowser = `evaluate failed: ${error}`;
        return false;
      });

    if (serverOk && browserOk) return;
    await page.waitForTimeout(300);
  }

  throw new Error(
    `Backend did not become healthy within ${timeoutMs}ms. ` +
      `Last direct probe of ${BACKEND_HEALTH_URL}: ${lastServer}. ` +
      `Last in-page probe of ${PAGE_HEALTH_URL}: ${lastBrowser}.`
  );
}

export async function uploadImageAndWaitForSceneCount(
  page: Page,
  imagePath: string,
  expectedSceneCount: number,
  timeoutMs = 90000,
) {
  await waitForBuilderShellReady(page, timeoutMs);

  const maxAttempts = 1;
  let lastError: unknown = null;
  let lastStatusText: string[] = [];

  for (let attempt = 1; attempt <= maxAttempts; attempt++) {
    const attemptBudget = Math.max(15000, Math.floor(timeoutMs / maxAttempts));
    const fileInput = imageUploadInput(page);
    await fileInput.setInputFiles([imagePath]);
    await clickStartBuildingIfVisible(page, attemptBudget);

    try {
      await waitForSidebarInteractive(page, attemptBudget);
      await expect
        .poll(async () => sceneItems(page).count(), { timeout: attemptBudget })
        .toBeGreaterThanOrEqual(expectedSceneCount);
      lastError = null;
      break;
    } catch (err) {
      lastError = err;
      // Read what the app says before touching anything: that status is the
      // evidence. Cancelling is only a reset between attempts, and with the
      // single attempt this helper makes, cancelling here destroyed the
      // evidence and then reported "Upload cancelled", a state the app had not
      // reached on its own.
      lastStatusText = await page
        .locator('.processing-status, [role="status"]')
        .allTextContents()
        .catch(() => []);
      if (attempt < maxAttempts) {
        const cancelBtn = page.getByRole('button', { name: /^Cancel$/ }).first();
        if (await cancelBtn.isVisible().catch(() => false)) {
          await cancelBtn.click().catch(() => undefined);
        }
        await page.waitForTimeout(800);
        await waitForSidebarInteractive(page, attemptBudget).catch(() => undefined);
      }
    }
  }

  if (lastError) {
    const statusText =
      lastStatusText.length > 0
        ? lastStatusText
        : await page
            .locator('.processing-status, [role="status"]')
            .allTextContents()
            .catch(() => []);
    throw new Error(
      `Scene count did not reach ${expectedSceneCount}. Status: ${statusText.join(' | ')}. ${String(lastError)}`,
    );
  }

  const lockOverlay = page.locator('.interaction-lock-overlay');
  if ((await lockOverlay.count()) > 0) {
    await expect(lockOverlay).not.toBeVisible({ timeout: timeoutMs });
  }
}

export async function loadProjectZipAndWait(page: Page, zipPath: string, timeoutMs = 90000) {
  // The builder shell has to be mounted before the hidden file inputs exist.
  // Several specs navigate straight to /builder and load a project without
  // waiting for it, so the wait belongs here rather than in each of them.
  await waitForBuilderShellReady(page, timeoutMs);
  const fileInput = page.locator('#sidebar-project-upload');
  await expect(fileInput).toHaveCount(1, { timeout: Math.min(timeoutMs, 15000) });
  await fileInput.setInputFiles(zipPath);
  /* setInputFiles has already fired the change event by the time we read the
     element back. The sidebar re-renders when the import starts, and a
     re-mounted input carries no files even though the app got the file - 44
     specs in the Dec 29 full run died on that read, not on the import. So a
     lost file is not judged here: the hydration wait below is what says
     whether the import started, and it names the cause when it did not. */
  const fileCount = await fileInput
    .evaluate((el: HTMLInputElement) => el.files?.length ?? 0)
    .catch(() => 0);
  if (fileCount < 1) {
    console.warn(
      '[E2E] project upload input re-mounted before its file count could be read; ' +
        'continuing to the hydration wait, which decides whether the import started',
    );
  }
  await fileInput.dispatchEvent('change');
  await clickStartBuildingIfVisible(page, timeoutMs);
  await waitForProjectHydration(page, timeoutMs);
  await waitForSidebarInteractive(page, timeoutMs);
  await waitForNavigationStabilization(page, Math.min(timeoutMs, 30000));
}

export async function loadStandardProject(page: Page, timeoutMs = 90000) {
  if (!fs.existsSync(STANDARD_PROJECT_ZIP)) {
    throw new Error(`Standard project zip not found: ${STANDARD_PROJECT_ZIP}`);
  }
  await loadProjectZipAndWait(page, STANDARD_PROJECT_ZIP, timeoutMs);
}

export async function waitForNavigationStabilization(page: Page, timeoutMs = 30000) {
  await page
    .waitForFunction(() => {
      const state = (window as any).store?.getState?.();
      const fsm = state?.navigationState?.navigationFsm;
      if (!fsm) return false;
      if (typeof fsm === 'string') return fsm === 'IdleFsm';
      return fsm?.TAG === 0;
    }, { timeout: timeoutMs })
    .catch(() => undefined);
}

export async function waitForViewerReady(page: Page, timeoutMs = 45000) {
  await expect(page.locator('#panorama-a.active, #panorama-b.active').first()).toBeVisible({
    timeout: timeoutMs,
  });
  await expect(page.locator('#react-hotspot-layer')).toBeVisible({ timeout: timeoutMs });
  await expect(page.getByRole('alert').filter({ hasText: 'Viewer not initialized' })).toHaveCount(0, {
    timeout: timeoutMs,
  });
}

/**
 * The Link Destination dialog opens from an Alt+click on the viewer stage.
 * Clicking the utility bar's Add Link and then the stage only starts drawing a
 * path, so it never shows the dialog these specs need.
 */
/**
 * Saving asks where the save should go: the sidebar Save opens a dialog with
 * Save to server, Save offline and Save both. Clicking the sidebar button alone
 * never starts a save, so specs that expect a save to happen have to answer it.
 */
export async function confirmServerSave(page: Page) {
  await page.getByRole('button', { name: 'Save to Server', exact: true }).click();
  const dialogSave = page.getByRole('button', { name: /Save to Server \(Default\)/i }).first();
  if (await dialogSave.isVisible({ timeout: 10000 }).catch(() => false)) {
    await dialogSave.click();
  }
}

/**
 * Rename the open project and leave the field, having made sure the project's
 * own name is in the field first and that the app registered the edit.
 *
 * Two things make a plain fill unreliable here. The name arrives with the load,
 * after the scenes do, so typing before it lands is typing for a project that is
 * not on screen yet - and the load replaces it. And the field is re-rendered
 * from the app's state as the load settles, so a fill whose input event lands on
 * a node that is being replaced is dropped: the text appears, React never sees
 * it, and the next render puts the project's name back. Real keystrokes go
 * through the keyboard rather than one synthetic input event, and the badge
 * going off "All changes saved" is the app's own confirmation that the edit
 * registered. If it did not, the edit is typed again once; a spec that asserts a
 * rename reaches the server should fail because the save did not happen, not
 * because a keystroke was lost on a re-render.
 */
export async function renameProject(page: Page, newName: string) {
  const badge = page.getByTestId('save-status');
  const nameInput = page.locator('#project-name-input');
  await expect
    .poll(async () => (await nameInput.inputValue()).length, { timeout: 30000 })
    .toBeGreaterThan(0);
  /* The load puts the project's name in the field while the field is still
     disabled for the load - a name is there before a person can type over it.
     Typing into a disabled input produces nothing at all, which is exactly the
     silent failure this helper exists to avoid. */
  await expect(nameInput).toBeEnabled({ timeout: 30000 });

  /* One fill, not a key at a time.
     The field is re-rendered while the load settles, and keys typed into a node
     that React has already replaced never reach the handler: the field still
     shows the project's own name afterwards, the debounce sees no change, and
     nothing is dispatched. `fill` sets the value and fires one input event
     against the element it resolves at that moment, which is the shape a
     person's single paste has. */
  const typeName = async () => {
    await nameInput.fill(newName);
    await nameInput.blur();
  };

  const registered = async () => {
    try {
      await expect
        .poll(async () => ((await badge.textContent()) ?? '').trim() !== 'All changes saved', {
          timeout: 8000,
        })
        .toBe(true);
      return true;
    } catch (_error) {
      return false;
    }
  };

  /* Prove the rename landed, in the field and in the state, and say what
     happened if it did not.
     This helper used to type twice and return either way, so a rename that
     never reached the reducer - the field showing the project's own name again,
     no SetTourName in the app's intent log - came out of the helper looking
     successful and the spec failed later on a count of requests that could
     never have been sent. A helper that cannot fail is not a step, it is a
     comment. */
  const landed = async (): Promise<boolean> => {
    try {
      await expect(nameInput).toHaveValue(newName, { timeout: 5000 });
      await expect
        .poll(
          async () =>
            page.evaluate(
              () => ((window as any).__RE_STATE__?.tourName ?? '') as string,
            ),
          { timeout: 5000 },
        )
        .toBe(newName);
      return true;
    } catch (_error) {
      return false;
    }
  };

  for (let attempt = 0; attempt < 3; attempt++) {
    await typeName();
    if (await landed()) return;
    await registered();
  }

  const observed = await page.evaluate(() => {
    const w = window as any;
    return {
      fieldValue: (document.getElementById('project-name-input') as HTMLInputElement | null)?.value ?? null,
      tourName: w.__RE_STATE__?.tourName ?? null,
      intent: (w.__VTB_SAVE_INTENT__ || []).slice(-20),
      gate: (w.__VTB_SAVE_GATE__ || []).slice(-3),
    };
  });
  throw new Error(
    `rename to "${newName}" never reached the app after three attempts: ${JSON.stringify(observed)}`,
  );
}

export async function openLinkModalAt(page: Page, x: number, y: number) {
  await page.keyboard.down('Alt');
  await page.locator('#viewer-stage').click({ position: { x, y } });
  await page.keyboard.up('Alt');
  await expect(page.locator('[role="dialog"]')).toBeVisible({ timeout: 15000 });
}

/* Place one hotspot at the viewer centre and prove it landed.
 *
 * This used to be a bare Alt+click with no assertion, and 15 call sites across
 * five spec files inherited it. Two things were wrong with that: the link tool
 * has to be armed before the click or the stage ignores it (see the comment in
 * export-templates.spec.ts), and nothing checked that a hotspot appeared, so a
 * call site that placed nothing still ran to completion. A helper that cannot
 * fail is not a step, it is a comment.
 *
 * The assertion is a count comparison rather than a bare visibility check,
 * because several fixtures already carry a hotspot on the first scene. */
export async function createHotspotAtViewerCenter(page: Page) {
  const linkEditor = page.locator('[role="dialog"]:has(#link-target)');
  /* Already open means a waypoint has already been placed: call sites that use
     the helper twice in one flow would otherwise click the open dialog instead
     of the stage. */
  if (await linkEditor.isVisible().catch(() => false)) return;

  const viewer = page.locator('#viewer-stage');
  await expect(viewer).toBeVisible({ timeout: 30000 });
  const box = await viewer.boundingBox();
  if (!box) throw new Error('Viewer not found');

  /* Arm the link tool by its own aria-label, which flips to "Close Link Mode"
     while it is on. Reading banner text instead meant a spec that armed the
     tool itself got it clicked a second time and turned back off.

     Both halves are asserted now. It used to click only when Add Link happened to
     be visible and then carry on regardless, so a click on an unarmed stage ran to
     completion and failed twenty seconds later on a dialog that was never going to
     open - export-templates:187 did exactly that on two heads. The failure now
     says which step was missing instead of which dialog did not appear. */
  const closeLinkMode = page.locator('button[aria-label="Close Link Mode"]');
  if (!(await closeLinkMode.isVisible().catch(() => false))) {
    const addLink = page.locator('button[aria-label="Add Link"]');
    await expect(addLink).toBeVisible({ timeout: 15000 });
    await addLink.click();
    await expect(closeLinkMode).toBeVisible({ timeout: 5000 });
  }

  /* Click off-centre, then ENTER: the click sets a waypoint and ENTER commits
     it. Off-centre because the exact centre of a scene that already carries a
     hotspot opens that hotspot's popover instead of placing a waypoint - which
     is what the linked fixtures do, and why two specs still found no link
     editor after the gesture itself was fixed. */
  await page.mouse.click(box.x + box.width * 0.35, box.y + box.height * 0.35);
  await page.keyboard.press('Enter');

  /* The proof that a waypoint was placed is the link editor opening; a hotspot
     has no marker until its link target is saved. */
  await expect(linkEditor).toBeVisible({ timeout: 20000 });
}

export async function selectFirstLinkTarget(page: Page) {
  const select = page.locator('#link-target');
  await expect(select).toBeVisible({ timeout: 10000 });

  const options = select.locator('option');
  const optionCount = await options.count();
  expect(optionCount).toBeGreaterThan(1);

  const firstTargetValue = await options.nth(1).getAttribute('value');
  if (!firstTargetValue) {
    throw new Error('No link target value found at index 1');
  }

  await page.selectOption('#link-target', firstTargetValue);
}

/**
 * Starts the tour's export through the controls the app actually has: the
 * sidebar's Publish Tour button, then Publish in the dialog it opens. Specs used
 * to wait for a button labelled "Export Tour" or "Download", which the sidebar
 * has never had, so they timed out on a control that does not exist.
 * Returns the download promise; await it to get the package.
 */
export async function startPublishExport(page: Page, timeoutMs = 90000) {
  const downloadPromise = page.waitForEvent('download', { timeout: timeoutMs });
  const dialog = page.locator('[role="dialog"]');
  // A caller may have opened the publish dialog already to fill it in.
  if (!(await dialog.isVisible().catch(() => false))) {
    const publishBtn = page.getByRole('button', { name: 'Publish Tour' });
    await expect(publishBtn).toBeVisible({ timeout: 20000 });
    await expect(publishBtn).toBeEnabled({ timeout: 20000 });
    await publishBtn.click();
    await expect(dialog).toBeVisible({ timeout: 15000 });
  }
  const dialogPublish = dialog.getByRole('button', { name: /publish/i });
  await expect(dialogPublish).toBeEnabled({ timeout: 15000 });
  await dialogPublish.click();
  return downloadPromise;
}

/**
 * The publish dialog keeps Publish disabled while any room has no name, and its
 * own notice says where to fix it: the row's menu, "Name this room". Rows that
 * already have a name have no such menu item, so they are skipped.
 */
export async function nameAllRooms(page: Page, names?: string[]) {
  const rows = page.locator('.scene-item');
  const count = await rows.count();
  const field = page.getByTestId('scene-room-name-input');
  for (let i = 0; i < count; i++) {
    const row = rows.nth(i);
    const actions = row.getByRole('button', { name: /^Actions for / });
    if ((await actions.count()) === 0) continue;
    await actions.click();
    const nameItem = page.getByRole('menuitem', { name: /Name this room/i });
    if ((await nameItem.count()) === 0) {
      await page.keyboard.press('Escape');
      continue;
    }
    await nameItem.click();
    await expect(field).toBeVisible({ timeout: 10000 });
    await field.fill(names?.[i] ?? `Room ${i + 1}`);
    await field.press('Enter');
    await expect(field).toBeHidden({ timeout: 10000 });
    await page.waitForTimeout(500);
  }
}

/* Read scenes and their hotspots out of the builder's own state.
   __RE_STATE__ has no `project` key: scenes live in `inventory`, a Belt map
   (a balanced tree of {l, v, r} nodes), ordered by `sceneOrder`. Specs that
   read state.project.scenes read undefined and report zero hotspots on a
   perfectly healthy project, so use this instead. */
export async function readSceneHotspotSummary(page: Page) {
  return page.evaluate(() => {
    const st: any = (window as any).__RE_STATE__ ?? (window as any).store?.getState?.() ?? null;
    const nodes: any[] = [];
    const walk = (node: any) => {
      if (!node || typeof node !== 'object') return;
      walk(node.l);
      if (node.v !== undefined) nodes.push(node.v);
      walk(node.r);
    };
    walk(st?.inventory ?? null);
    const byId = new Map<string, any>();
    for (const n of nodes) {
      const scene = n?.scene ?? n;
      if (scene && typeof scene === 'object' && scene.id) byId.set(String(scene.id), scene);
    }
    const order: string[] = Array.isArray(st?.sceneOrder) ? st.sceneOrder : [];
    const scenes = order.map((id, index) => {
      const scene = byId.get(String(id)) ?? {};
      const hotspots = Array.isArray(scene.hotspots) ? scene.hotspots : [];
      return {
        index,
        id: String(id),
        name: scene.name ?? null,
        hotspotCount: hotspots.length,
        linkIds: hotspots.map((h: any) => h?.linkId ?? null),
        isAutoForward: !!scene.isAutoForward,
      };
    });
    return {
      sceneCount: scenes.length,
      totalHotspots: scenes.reduce((acc, s) => acc + s.hotspotCount, 0),
      scenes,
      activeIndex: st?.activeIndex ?? null,
    };
  });
}

/* When a save spec fails, the question is always "why did nothing get sent".
   The app records the save gate's inputs on every pass, so print them instead
   of guessing from a count of requests. */
export async function dumpSaveDiagnostics(page: Page, label: string) {
  try {
    const info = await page.evaluate(() => {
      const gate = ((window as any).__VTB_SAVE_GATE__ ?? []).slice(-6);
      /* The gate says whether a save was allowed; the timer says what the send
         found when it was due, which is the only place an in-flight flag or an
         empty scene list is visible. The name-field history says whether the
         field ever dispatched the value the state ended up holding. */
      const timers = ((window as any).__VTB_SAVE_TIMER__ ?? []).slice(-6);
      const nameField = ((window as any).__VTB_NAME_FIELD__ ?? []).slice(-24);
      const reName = (window as any).__RE_STATE__?.tourName ?? null;
      const logs = ((window as any).__VTB_LOGS__ ?? []).slice(-40);
      const saveLogs = logs.filter((r: any) => /Save|Draft|Sync|snapshot/i.test(String(r?.module ?? '') + ' ' + String(r?.message ?? '')));
      return {
        gate,
        timers,
        nameField,
        reName,
        saveLogs: saveLogs.map((r: any) => ({ module: r.module, message: r.message, data: r.data })),
        badge: document.querySelector('[data-testid="save-status"]')?.textContent ?? null,
        boot: ((window as any).__BOOTDBG__ ?? []).slice(-8),
      };
    });
    console.log('SAVE_DIAG ' + label + ' ' + JSON.stringify(info).slice(0, 3000));
  } catch (error) {
    console.log('SAVE_DIAG ' + label + ' FAILED ' + String(error).slice(0, 200));
  }
}
