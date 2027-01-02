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
  skipUnlessRenderable,
} from './e2e-helpers';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const FIXTURES_DIR = path.join(__dirname, 'fixtures');
/* image.jpg is a 515x240 PNG with a .jpg name. It is not a panorama and the name
   is wrong, but its bytes carry the EXIF the unit tests parse and fifty call
   sites reference the name, so it stays as it is. Pannellum's "this panorama is
   too big for your device! It's 515px wide" is about this file. */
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
    /* What this can assert on CI, and why it is not a download.
     *
     * The teaser encodes and then hands the file to the browser: 673 frames and
     * 1,476,558 bytes in 14s, DETERMINISTIC_ENCODER_FINISHED, then SAVING_FILE
     * from DownloadSystem.saveBlob, which appends an anchor carrying a blob href
     * and a download attribute and clicks it. No download event ever arrives, and
     * a probe that made its own blob, its own anchor and its own click in the same
     * page got no event either: this environment does not deliver blob downloads
     * to Playwright at all. Waiting for one measured the environment, not the app.
     *
     * So the assertion is the handoff itself - the byte count the app reported, and
     * the anchor it clicked - and the end-to-end download stays with the
     * real-browser run, which produced an 18.9 MB file from this same head.
     */
    /* 330s: the loop below gives up on its own at 300s, and its message names the
       frame count it stopped at, which a Playwright timeout would not. */
    test.setTimeout(330000);
    await skipUnlessRenderable(page);

    const pageErrors: string[] = [];
    page.on('pageerror', error => pageErrors.push(String(error)));
    const consoleLines: string[] = [];
    page.on('console', message => consoleLines.push(message.text()));

    await prepareThreeHotspots(page);

    const teaserBtn = page.locator('button[aria-label="Create Teaser"]');
    await expect(teaserBtn).toBeVisible({ timeout: 10000 });
    await teaserBtn.click();

    const styleModal = page.locator('.modal-teaser-style');
    await expect(styleModal).toBeVisible();
    // The style chooser is gone: the modal is "Teaser Settings" and Cinematic is
    // the only style, so generating is one click (SidebarActionsSupport.teaserModalConfig).
    await styleModal.getByRole('button', { name: 'Generate Teaser' }).click();

    const processingCard = page.locator('.sidebar-processing-card');
    await expect(processingCard).toBeVisible({ timeout: 15000 });

    /* The encode finished and the file was handed over. 150s is above the 14s this
       takes when the runner is free and the ~55s it takes locally; a runner that
       cannot finish in that window has not reached the handoff at all, and the
       message says so. */
    /* The wait watches progress, not a clock. The encoder reports its frame count
       as it goes, so a slow encode that keeps advancing passes however long it
       takes, a dead one fails as soon as the count stops moving, and an encode that
       finishes without reaching the download reads as its own shape. A fixed budget
       on a loaded runner calls a slow encode a broken one, which is the same mistake
       as waiting for a download event this environment never fires. */
    const startedAt = Date.now();
    let lastFrames = -1;
    let lastAdvanceAt = Date.now();
    let savingLine = '';
    const stallLimitMs = 60000;
    while (Date.now() - startedAt < 300000) {
      savingLine = consoleLines.find(line => line.includes('SAVING_FILE')) ?? '';
      if (savingLine) break;
      const frames = consoleLines.map(line => /encoded frames=(\d+)/.exec(line)).filter(Boolean).pop();
      const framesNow = frames ? Number(frames[1]) : -1;
      if (framesNow !== lastFrames) {
        lastFrames = framesNow;
        lastAdvanceAt = Date.now();
      } else if (
        /* Before the first frame the encoder may still be starting; once frames are
           moving, a stretch with no new one is the failure this waits for. */
        Date.now() - lastAdvanceAt > (lastFrames < 0 ? stallLimitMs * 2 : stallLimitMs)
      ) {
        /* Ask the page what its renderer looks like at the moment of the stall.
           The same runner passed the fresh-context probe before the suite, so a
           0px or missing context here means the context died during the run
           rather than never existing - two different problems that look the same
           from the outside. */
        const rendererAtStall = await page.evaluate(() => {
          const canvas = document.createElement('canvas');
          const gl = (canvas.getContext('webgl2') ?? canvas.getContext('webgl')) as WebGLRenderingContext | null;
          if (!gl) return { context: false };
          const maxTexture = gl.getParameter(gl.MAX_TEXTURE_SIZE) as number;
          const lost = gl.isContextLost();
          gl.getExtension('WEBGL_lose_context')?.loseContext();
          return { context: true, maxTexture, lost };
        });
        console.log(
          'TEASER_STAGE_DIAG ' +
            JSON.stringify({ stalledAtFrames: lastFrames, rendererAtStall, tail: consoleLines.slice(-25) }),
        );
        throw new Error(
          `teaser encode stopped advancing at ${lastFrames} frames for ${stallLimitMs}ms - a stalled encode, not a slow one`,
        );
      }
      await page.waitForTimeout(500);
    }
    expect(savingLine, `no handoff; console tail: ${JSON.stringify(consoleLines.slice(-15))}`).toContain('SAVING_FILE');

    const size = Number(/size:\s*(\d+)/.exec(savingLine)?.[1] ?? 0);
    /* A teaser is megabytes. A zero or tiny size would mean an empty blob was
       handed to the browser, which is the failure this used to be blind to. */
    expect(size, `SAVING_FILE carried no size: ${savingLine}`).toBeGreaterThan(100000);

    /* The anchor the app clicked, read while it is still there: saveBlob removes
       it and revokes the URL after 60s. */
    const anchor = await page.evaluate(() => {
      const a = document.querySelector('a[download][href^="blob:"]') as HTMLAnchorElement | null;
      return a ? { download: a.getAttribute('download') ?? '', href: a.getAttribute('href') ?? '' } : null;
    });
    expect(anchor, 'no anchor carrying a blob href and a download attribute was left in the page').not.toBeNull();
    expect((anchor as NonNullable<typeof anchor>).download).toContain('.webm');
    expect((anchor as NonNullable<typeof anchor>).href.startsWith('blob:')).toBe(true);

    expect(pageErrors, 'the page threw while encoding the teaser').toEqual([]);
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
