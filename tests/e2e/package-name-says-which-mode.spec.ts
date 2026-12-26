import { test, expect } from '@playwright/test';
import path from 'path';
import { setupAIObservability } from './ai-helper';
import { loadProjectZipAndWait, resetClientState, setupAuthentication, waitForBuilderShellReady } from './e2e-helpers';

// Two packages exported from the same tour used to arrive as the same file name,
// so nobody could tell which one they had. The name now says what is inside.
const LINKED_ZIP = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_linked.vt.zip');

const exportAndGetName = async (page, tickStandalone: boolean) => {
  const downloadPromise = page.waitForEvent('download', { timeout: 240000 });
  await page.getByRole('button', { name: 'Publish Tour' }).click();
  await page.waitForTimeout(1500);
  if (tickStandalone) {
    await page.getByLabel(/Standalone HTML/i).check();
    await page.waitForTimeout(500);
  }
  const confirm = page.getByRole('dialog').getByRole('button', { name: 'Publish', exact: true });
  if (await confirm.isVisible({ timeout: 10000 }).catch(() => false)) await confirm.click();
  const download = await downloadPromise;
  return download.suggestedFilename();
};

test.describe('The package name says which mode it is', () => {
  test.beforeEach(async ({ page }) => {
    await setupAIObservability(page);
    await setupAuthentication(page, 'dev-token');
    await resetClientState(page, { authToken: 'dev-token' });
    await waitForBuilderShellReady(page);
    await loadProjectZipAndWait(page, LINKED_ZIP, 90000);
  });

  test('a web package says web and a standalone package says standalone', async ({ page }) => {
    test.setTimeout(600000);

    const webName = await exportAndGetName(page, false);
    expect(webName, 'a web package is named as one').toMatch(/_web\.zip$/);

    await page.reload();
    await waitForBuilderShellReady(page);
    await page.waitForTimeout(3000);

    const standaloneName = await exportAndGetName(page, true);
    expect(standaloneName, 'a standalone package is named as one').toMatch(/_standalone\.zip$/);
    expect(standaloneName, 'the two packages must not share a name').not.toBe(webName);
  });
});
