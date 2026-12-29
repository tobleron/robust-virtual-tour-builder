import { expect, test } from '@playwright/test';
import path from 'node:path';
import { setupAIObservability } from './ai-helper';
import { loadProjectZipAndWait, nameAllRooms, resetClientState, setupAuthentication, waitForBuilderShellReady } from './e2e-helpers';

const UNTAGGED_ONE = path.resolve(process.cwd(), 'tests/e2e/fixtures/untagged-one.vt.zip');

/* The publish gate has to be readable. It used to be a red toast that said
   "Export blocked" twice and ran off the right edge of the window; the gate then
   moved to the button - Publish disabled while a room has no name - which told
   the person they could not publish but not what to do about it. The gate now
   names the rooms holding the tour, and this test proves the whole arc: the
   notice names a room, the buttons refuse, and naming the room clears both. */
test('the publish gate names the room holding the tour, and clears when it is named', async ({ page }) => {
  test.setTimeout(200000);
  await page.setViewportSize({ width: 1100, height: 720 });
  await setupAIObservability(page);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await page.goto('/builder');
  await waitForBuilderShellReady(page);
  await loadProjectZipAndWait(page, UNTAGGED_ONE);
  await page.waitForTimeout(2000);

  /* What is missing, said in the sidebar before the dialog is opened, in words
     a person can act on. */
  const notice = page.getByTestId('publish-gate-notice');
  await expect(notice).toBeVisible({ timeout: 15000 });
  const noticeText = (await notice.innerText()).replace(/\s+/g, ' ').trim();
  console.log('GATE notice:', JSON.stringify(noticeText));
  expect(noticeText).toMatch(/^Name 1 room to publish: /);
  const namedRoom = noticeText.replace(/^Name 1 room to publish: /, '').trim();
  expect(namedRoom.length).toBeGreaterThan(0);

  // The refusal is on the control: the sidebar's Publish and the dialog's confirm.
  await page.getByRole('button', { name: /^Publish Tour$/i }).first().click();
  await expect(page.getByRole('button', { name: /^Publish$/i }).first()).toBeDisabled();
  await page.getByRole('button', { name: /^Cancel$/i }).first().click();
  await page.waitForTimeout(500);

  /* And it clears. A message that stays after the problem is fixed is a new
     lie, so this is the half that matters. */
  await nameAllRooms(page, [`${namedRoom} named`]);
  await expect(notice).toHaveCount(0, { timeout: 15000 });
  await expect(page.getByRole('button', { name: /^Publish Tour$/i }).first()).toBeEnabled({
    timeout: 15000,
  });
});
