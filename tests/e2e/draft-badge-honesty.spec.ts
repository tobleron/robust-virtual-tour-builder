import { expect, test } from '@playwright/test';
import path from 'path';
import { setupAIObservability } from './ai-helper';
import {
  loadProjectZipAndWait,
  resetClientState,
  setupAuthentication,
  waitForBuilderShellReady,
} from './e2e-helpers';

const LINKED_ZIP = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_linked.vt.zip');
const NOTICE = "last session's changes were not restored";

/* The badge may only say a draft was not restored when the draft really holds
   work the server copy does not. Opening a project writes a draft, so every
   clean load has a draft that is newer than the last sync; f74d1887 announced
   that as lost work. These three cases pin the condition down.

   The project is made here rather than assumed: this used to open a fixed id
   and rely on some earlier spec in the shard having created it, so on its own -
   and in any run where the spec order changed - it opened a project the server
   did not have, the builder blocked saving, and the baseline had nothing to
   read. */
test('draft badge tells restored, older and genuinely newer drafts apart', async ({ page }) => {
  test.setTimeout(280000);
  await setupAIObservability(page);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await waitForBuilderShellReady(page);
  await loadProjectZipAndWait(page, LINKED_ZIP, 90000);

  const badge = page.getByTestId('save-status');
  await expect(badge).toHaveText('All changes saved', { timeout: 30000 });

  const projectId = new URL(page.url()).searchParams.get('projectId') ?? '';
  expect(projectId).toBeTruthy();
  const SYNC_KEY = `vtb_last_server_sync_at:${projectId}`;
  const RECORD_KEY = `vtb_draft:${projectId}`;

  const seeded = await page.evaluate(
    keys => {
      let record: any = {};
      try {
        record = JSON.parse(localStorage.getItem(keys.recordKey) || '{}');
      } catch {
        record = {};
      }
      return {
        /* The signature of the work this project now holds, as the save that
           ran on the load wrote it. */
        signature: localStorage.getItem(keys.draftSignature) || null,
        sync: localStorage.getItem(keys.sync),
        /* A record claims the server does not have this work. A clean load of a
           project the server already holds may leave none at all, which is the
           honest outcome and not something to require a record for. */
        record: record.projectId ?? null,
      };
    },
    { sync: SYNC_KEY, recordKey: RECORD_KEY, draftSignature: 'vtb_draft_signature' },
  );
  const cleanBadge = ((await badge.textContent()) ?? '').trim();
  console.log('SEED baseline', JSON.stringify(seeded), 'badge', JSON.stringify(cleanBadge));
  /* What matters about the baseline is the badge, not the storage: a clean load
     of work the server already has must not announce that work was left behind,
     and the signature is needed to seed the three cases below. */
  expect(cleanBadge).not.toContain(NOTICE);
  expect(seeded.signature).toBeTruthy();

  /* Seeded at document start of the next page: a save can still run on the
     page being left behind (the app flushes on hide), and it would rewrite the
     draft and its signature between the seed and the reload. */
  /* The draft record carries the project id next to the work, so this seeds the
     record for this project rather than the three keys that used to be shared by
     every project on the origin. */
  const setKeys = async (syncAt: number, signature: string, draftSavedAt?: number) => {
    await page.addInitScript(
      args => {
        localStorage.setItem(args.syncKey, String(args.syncAt));
        localStorage.setItem(
          args.recordKey,
          JSON.stringify({
            projectId: args.projectId,
            signature: args.signature,
            savedAt: args.draftSavedAt,
            baseVersion: '',
            tabId: 'test-tab',
          })
        );
      },
      { syncKey: SYNC_KEY, recordKey: RECORD_KEY, syncAt, signature, draftSavedAt: draftSavedAt ?? Date.now(), projectId },
    );
  };

  /* Wait for the badge to settle instead of waiting a fixed six seconds. The
     save-status passes through restoring and saving states after a reload, and
     on a loaded runner six seconds was not always enough: the identical-draft
     case then read a notice left over from the previous state, which looked
     like the badge calling identical work newer. Poll until the text stops
     changing, and fail loudly rather than silently returning an empty string. */
  const reloadAndReadBadge = async () => {
    await page.reload();
    await waitForBuilderShellReady(page);
    let last = '';
    const deadline = Date.now() + 30000;
    while (Date.now() < deadline) {
      let text = '';
      try {
        text = ((await badge.textContent({ timeout: 2000 })) ?? '').trim();
      } catch {
        text = '';
      }
      if (text !== '' && text === last) return text;
      last = text;
      await page.waitForTimeout(500);
    }
    throw new Error(`draft badge did not settle within 30s (last text: ${JSON.stringify(last)})`);
  };

  // 1. Identical draft: newer than the sync, same content. Nothing was lost.
  await setKeys(Date.now() - 60000, seeded.signature as string);
  const identical = await reloadAndReadBadge();
  console.log('CASE identical draft badge:', JSON.stringify(identical));
  expect(identical).not.toContain(NOTICE);

  // 2. Older draft with different content: the server copy is ahead of it.
  const currentSignature =
    (await page.evaluate(
      k => localStorage.getItem(k) || '',
      'vtb_draft_signature',
    )) ?? '';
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
