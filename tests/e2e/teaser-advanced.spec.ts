import { test, expect } from '@playwright/test';
import path from 'path';
import { fileURLToPath } from 'url';
import { setupAIObservability } from './ai-helper';
import {
  resetClientState,
  uploadImageAndWaitForSceneCount,
  waitForBuilderShellReady,
  waitForNavigationStabilization,
  setupAuthentication,
} from './e2e-helpers';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const FIXTURES_DIR = path.join(__dirname, 'fixtures');
const IMAGE_PATH_1 = path.join(FIXTURES_DIR, 'image.jpg');
const IMAGE_PATH_2 = path.join(FIXTURES_DIR, 'image2.jpg');

test.describe('Teaser Advanced Features', () => {
  test.beforeEach(async ({ page }) => {
    await setupAIObservability(page);
    await setupAuthentication(page, 'dev-token');
    await resetClientState(page, { authToken: 'dev-token' });

    await waitForBuilderShellReady(page);
    await page.waitForTimeout(500);
  });

  // Adding a link is a two-step flow in the viewer: "Add Link" starts the
  // draft, the click on the stage places its first point, and Enter finishes the
  // line and opens the destination dialog. The old version of this helper
  // clicked the stage once and expected the dialog, which stopped being true
  // when the draft/line flow landed (src/systems/LinkEditorLogic.res).
  async function createLinkAt(page: any, x: number, y: number) {
    const addLinkBtn = page.locator('#viewer-utility-bar button[aria-label="Add Link"]');
    await addLinkBtn.click();
    await page.locator('#viewer-stage').click({ position: { x, y } });
    await page.keyboard.press('Enter');

    const select = page.locator('#link-target');
    await expect(select).toBeVisible({ timeout: 10000 });
    await select.selectOption({ index: 1 });
    await page.getByRole('button', { name: 'Save Link' }).click();
    await expect(page.locator('[role="dialog"]')).toBeHidden({ timeout: 10000 });
  }

  async function prepareThreeHotspots(page: any) {
    // Reset and upload first scene
    await uploadImageAndWaitForSceneCount(page, IMAGE_PATH_1, 1);
    await waitForNavigationStabilization(page);

    // Upload second scene
    await uploadImageAndWaitForSceneCount(page, IMAGE_PATH_2, 2);
    await waitForNavigationStabilization(page);

    // Create 3 hotspots (2 links) to meet teaserReady requirement (totalHotspots >= 3)
    await createLinkAt(page, 300, 300);
    await createLinkAt(page, 500, 300);
    await createLinkAt(page, 400, 500);

    // The links have to reach the project, not just close the dialog: the
    // viewer renders one hotspot per saved link, and each one carries a target.
    await expect(page.locator('[id^="hs-react-"]')).toHaveCount(3, { timeout: 15000 });

    await nameAllRooms(page);
  }

  // A project with unnamed rooms cannot be teased or exported, and the app says
  // so: "Export blocked: Scenes 1, 2 have no room name yet. Name each room from
  // the ... menu on its scene row". The refusal is correct, so the project these
  // tests build has to name its rooms before it asks for a teaser.
  async function nameAllRooms(page: any) {
    const rows = page.locator('.scene-item');
    const count = await rows.count();
    for (let i = 0; i < count; i++) {
      const row = rows.nth(i);
      await row.locator('button[aria-label^="Actions for"]').click();
      await page.getByText('Name this room', { exact: true }).click();
      const input = page.getByTestId('scene-room-name-input');
      await expect(input).toBeVisible({ timeout: 5000 });
      await input.fill(`Room ${i + 1}`);
      await input.press('Enter');
      await expect(input).toBeHidden({ timeout: 5000 });
    }
  }

  test('should use Cinematic style (default, only working style)', async ({ page }) => {
    /* 300s, above the 240s download wait below. At 180s the test timed out while
       its own wait was still counting, so a slow encode reported "Test timeout
       exceeded" instead of waiting the budget the comment below promises - the
       wait was raised to 240s and this number was left behind. */
    test.setTimeout(300000);

    /* The page's own log is where SAVING_FILE and the encoder's lines go, and
       this spec never captured it, so "no download" could not be told apart
       from "saveBlob never ran". Only the interesting prefixes are forwarded. */
    page.on('console', msg => {
      const text = msg.text();
      if (/TeaserEncoder|SAVING_FILE|Download|TeaserRecorder|DETERMINISTIC/.test(text)) {
        console.log('[page] ' + text.slice(0, 300));
      }
    });

    await prepareThreeHotspots(page);

    /* One control, and it is the one the app binds. A lookalike with the same
       label would make the count two, and a test that clicked the wrong one
       would fail here rather than three runs later. */
    const teaserBtn = page.locator('button[aria-label="Create Teaser"]');
    await expect(teaserBtn).toBeVisible({ timeout: 10000 });
    const teaserBtnCount = await teaserBtn.count();
    console.log(
      'TEASER_CONTROL ' +
        JSON.stringify({
          count: teaserBtnCount,
          html: (await teaserBtn.first().evaluate(el => el.outerHTML)).slice(0, 240),
        })
    );
    expect(teaserBtnCount, 'exactly one control should carry the Create Teaser label').toBe(1);
    await teaserBtn.click();

    const styleModal = page.locator('.modal-teaser-style');
    await expect(styleModal).toBeVisible();
    // The style chooser is gone: the modal is "Teaser Settings" and Cinematic is
    // the only style, so generating is one click (SidebarActionsSupport.teaserModalConfig).
    await styleModal.getByRole('button', { name: 'Generate Teaser' }).click();

    // Expect the processing card to appear
    const processingCard = page.locator('.sidebar-processing-card');
    await expect(processingCard).toBeVisible({ timeout: 15000 });

    /* The app keeps its own ledger of the encode: window.__TEASER_DIAG__ is an
       array the encoder pushes to (a frame entry every 60 frames, and a done
       record at the end). Reading it tells the three shapes apart that all end
       as "no download in 240 seconds":
         never started - no entries and no phase, the click never reached the
                         recorder;
         parked        - the card says Rendering Frames while the ledger stays
                         empty or stuck at 60, the encoder produces nothing;
         running/pass  - frames climbing 60/300/900 and then a done record.
       A red from this names which one, which is the difference between a re-run
       and a fix. */
    const readLedger = () =>
      page.evaluate(() => {
        const raw = (window as any).__TEASER_DIAG__;
        const entries = Array.isArray(raw) ? raw : [];
        const done = entries.find((e: any) => e && e.done) ?? null;
        const frames = entries
          .filter((e: any) => e && typeof e.f === 'number')
          .map((e: any) => e.f);
        const card = document.querySelector('.sidebar-processing-card');
        return {
          diagN: entries.length,
          frames,
          done,
          phase: card?.textContent?.slice(0, 160) ?? null,
          downloadAnchors: Array.from(document.querySelectorAll('a[download]')).map((a: any) => ({
            download: a.getAttribute('download'),
            href: String(a.getAttribute('href')).slice(0, 40),
          })),
          last: entries[entries.length - 1] ?? null,
        };
      });

    const samples: Array<{ at: number; ledger: any }> = [];
    let elapsed = 0;
    for (const at of [1000, 5000, 15000, 45000]) {
      await page.waitForTimeout(at - elapsed);
      elapsed = at;
      samples.push({ at, ledger: await readLedger() });
    }
    console.log('TEASER_LEDGER ' + JSON.stringify(samples));

    // Wait for the download event, which signifies completion
    /* 240s, the same budget simulation-teaser uses for the same operation. This
       teaser renders in ~55s end to end locally; on a CI runner at two to three
       times that, 120s cuts the download off mid-encode and the test reports a
       missing download rather than a slow one. */
    /* No fifth number. The encode takes ~55s locally and did not finish in 240s on
       a CI runner, and raising the budget again would be guessing which of the two
       it is: stuck, or merely starved of CPU. When the download does not arrive,
       print what the processing card was saying at that moment - a percentage that
       is still moving means starved, a stage that has not changed means stuck - so
       the next decision is made on evidence rather than on a bigger timeout. */
    let download;
    try {
      download = await page.waitForEvent('download', { timeout: 240000 });
    } catch (err) {
      const diag = await page.evaluate(() => {
        const card = document.querySelector('.sidebar-processing-card');
        const bar = document.querySelector('.sidebar-processing-card progress, [role="progressbar"]');
        /* The first version of this payload said only that the card had no text
           and no progress. That cannot tell "the viewer never mounted" from
           "the viewer mounted and never reported ready", which are different
           bugs - so it now records whether the stage and its canvas exist at
           the moment of failure, and the navigation FSM state, which is the
           last state the viewer reached. */
        const st: any = (window as any).__RE_STATE__ || {};
        const nav: any = st.navigationState || {};
        return {
          cardText: card?.textContent?.slice(0, 300) ?? null,
          progress: bar?.getAttribute('aria-valuenow') ?? bar?.getAttribute('value') ?? null,
          overlay: !!document.querySelector('#teaser-overlay'),
          viewerStage: !!document.querySelector('#viewer-stage'),
          viewerCanvas: !!document.querySelector('#viewer-stage canvas'),
          /* String() on a ReScript variant prints "[object Object]", which is
             useless in exactly the case this exists for. JSON is the honest
             rendering: it shows the variant tag and its payload. */
          fsm: nav.navigationFsm === undefined ? null : JSON.stringify(nav.navigationFsm),
          navKeys: Object.keys(nav).slice(0, 12),
          /* Written by the app only when the scene-load deadline fires, so a
             normal load leaves this null. It says which scene the deadline was
             waiting on, how long it ran, and whether the viewer had arrived by
             then - the difference between "still loading" and "loaded, but
             nobody told the FSM". */
          loadDeadline: (window as any).__VTB_LOAD_DEADLINE__ ?? null,
        };
      });
      console.log('TEASER_ENCODE_DIAG ' + JSON.stringify(diag));
      const finalLedger = await readLedger();
      const verdict = finalLedger.done
        ? 'pass'
        : finalLedger.diagN === 0
        ? 'never-started'
        : finalLedger.frames.length <= 1
        ? 'parked'
        : 'running-but-unfinished';
      console.log('TEASER_VERDICT ' + JSON.stringify({ verdict, ...finalLedger }));
      throw err;
    }
    expect(download.suggestedFilename()).toContain('.webm');
  });

  test('should cancel teaser recording via cancel button', async ({ page }) => {
    test.setTimeout(180000);

    await prepareThreeHotspots(page);

    const teaserBtn = page.locator('button[aria-label="Create Teaser"]');
    await teaserBtn.click();

    const styleModal = page.locator('.modal-teaser-style');
    await expect(styleModal).toBeVisible();
    // The style chooser is gone: the modal is "Teaser Settings" and Cinematic is
    // the only style, so generating is one click (SidebarActionsSupport.teaserModalConfig).
    await styleModal.getByRole('button', { name: 'Generate Teaser' }).click();

    const processingCard = page.locator('.sidebar-processing-card');
    await expect(processingCard).toBeVisible({ timeout: 15000 });

    const cancelBtn = processingCard.locator('button:has-text("Cancel")');
    await cancelBtn.click();

    await expect(processingCard).toBeHidden({ timeout: 10000 });
  });

  test('should display teaser progress bar with percentage', async ({ page }) => {
    test.setTimeout(120000);

    await prepareThreeHotspots(page);

    const teaserBtn = page.locator('button[aria-label="Create Teaser"]');
    await teaserBtn.click();
    await page.locator('.modal-teaser-style').getByRole('button', { name: 'Generate Teaser' }).click();

    const processingCard = page.locator('.sidebar-processing-card');
    const pctLabel = processingCard.locator('.sidebar-progress-percentage');

    await expect(pctLabel).toBeVisible({ timeout: 15000 });
    const text = await pctLabel.textContent();
    expect(text).toContain('%');
  });


});
