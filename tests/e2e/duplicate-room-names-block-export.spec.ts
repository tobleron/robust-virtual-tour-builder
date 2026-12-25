import { test, expect } from '@playwright/test';
import path from 'path';
import { setupAIObservability } from './ai-helper';
import { loadProjectZipAndWait, resetClientState, setupAuthentication, waitForBuilderShellReady } from './e2e-helpers';

// Two rooms called "Kitchen". A package names each room's image after the room,
// so these two would share one image: one room would show the other's picture,
// or one would overwrite the other. The export has to refuse and say why.
const DUP_ZIP = path.resolve(process.cwd(), 'tests/e2e/fixtures/dup-names.vt.zip');

test('two rooms with the same name are refused before anything is uploaded', async ({ page }) => {
  test.setTimeout(240000);
  await setupAIObservability(page);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await waitForBuilderShellReady(page);

  const packageRequests: string[] = [];
  page.on('request', request => {
    if (request.method() === 'POST' && new URL(request.url()).pathname.includes('create-tour-package')) {
      packageRequests.push(request.url());
    }
  });

  await loadProjectZipAndWait(page, DUP_ZIP, 90000);
  await page.waitForTimeout(1500);

  const publish = page.getByRole('button', { name: 'Publish Tour' });
  await expect(publish).toBeEnabled({ timeout: 30000 });
  await publish.click();
  const confirm = page.getByRole('dialog').getByRole('button', { name: 'Publish', exact: true });
  if (await confirm.isVisible({ timeout: 10000 }).catch(() => false)) await confirm.click();

  const toast = page.locator('.viewer-toast').first();
  await expect(toast).toBeVisible({ timeout: 20000 });
  await expect(toast).toContainText('would share one image in the package');
  await expect(toast).toContainText('Kitchen');
  await expect(toast).toContainText('Rename one of them');

  expect(packageRequests, 'nothing may be uploaded for a package that cannot be built').toEqual([]);
});
