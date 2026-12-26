import { expect, test } from '@playwright/test';
import { setupAIObservability } from './ai-helper';
import { resetClientState, setupAuthentication, waitForBuilderShellReady } from './e2e-helpers';

const PROJECT_ID = 'test-tour-linked';
const SYNC_KEY = `vtb_last_server_sync_at:${PROJECT_ID}`;
const NOTICE = "last session's changes were not restored";

/* The badge may only say a draft was not restored when the draft really holds
   work the server copy does not. Opening a project writes a draft, so every
   clean load has a draft that is newer than the last sync; f74d1887 announced
   that as lost work. These three cases pin the condition down. */
test('draft badge tells restored, older and genuinely newer drafts apart', async ({ page }) => {
  test.setTimeout(280000);
  await setupAIObservability(page);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await page.goto(`/builder?projectId=${PROJECT_ID}`);
  await waitForBuilderShellReady(page);
  await page.waitForTimeout(9000);

  const badge = page.getByTestId('save-status');

  const seeded = await page.evaluate(
    keys => ({
      signature: localStorage.getItem('vtb_draft_signature'),
      sync: localStorage.getItem(keys.sync),
      project: localStorage.getItem('vtb_draft_project_id'),
    }),
    { sync: SYNC_KEY },
  );
  console.log('SEED baseline', JSON.stringify(seeded));
  expect(seeded.project).toBe(PROJECT_ID);
  expect(seeded.signature).toBeTruthy();

  /* Seeded at document start of the next page: a save can still run on the
     page being left behind (the app flushes on hide), and it would rewrite the
     draft and its signature between the seed and the reload. */
  const setKeys = async (syncAt: number, signature: string) => {
    await page.addInitScript(
      args => {
        localStorage.setItem(args.syncKey, String(args.syncAt));
        localStorage.setItem('vtb_draft_signature', args.signature);
        localStorage.setItem('vtb_draft_project_id', args.projectId);
      },
      { syncKey: SYNC_KEY, syncAt, signature, projectId: PROJECT_ID },
    );
  };

  const reloadAndReadBadge = async () => {
    await page.reload();
    await waitForBuilderShellReady(page);
    await page.waitForTimeout(6000);
    return ((await badge.textContent()) ?? '').trim();
  };

  // 1. Identical draft: newer than the sync, same content. Nothing was lost.
  await setKeys(Date.now() - 60000, seeded.signature as string);
  const identical = await reloadAndReadBadge();
  console.log('CASE identical draft badge:', JSON.stringify(identical));
  expect(identical).not.toContain(NOTICE);

  // 2. Older draft with different content: the server copy is ahead of it.
  const currentSignature = (await page.evaluate(() => localStorage.getItem('vtb_draft_signature'))) ?? '';
  await setKeys(Date.now() + 3600000, `${currentSignature}-other`);
  const older = await reloadAndReadBadge();
  console.log('CASE older draft badge:', JSON.stringify(older));
  expect(older).not.toContain(NOTICE);

  // 3. Genuinely newer draft holding different work: the one case worth saying.
  await setKeys(Date.now() - 60000, `${currentSignature}-other`);
  const newer = await reloadAndReadBadge();
  console.log('CASE newer differing draft badge:', JSON.stringify(newer));
  expect(newer).toContain(NOTICE);
});
