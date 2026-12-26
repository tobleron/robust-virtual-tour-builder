import { test, expect } from '@playwright/test';
import path from 'path';
import { setupAIObservability } from './ai-helper';
import { loadProjectZipAndWait, resetClientState, setupAuthentication, waitForBuilderShellReady } from './e2e-helpers';

// One room is a real tour. Publish used to need a hotspot, so a broker with a
// single room had a dead button and never saw the reason it was dead.
const SINGLE_ZIP = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour.vt.zip');

test('a one-room tour can be published', async ({ page }) => {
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

  await loadProjectZipAndWait(page, SINGLE_ZIP, 90000);
  await page.waitForTimeout(1500);

  // The regression: a tour with one room and no hotspots is publishable.
  const publish = page.getByRole('button', { name: 'Publish Tour' });
  await expect(publish).toBeEnabled({ timeout: 30000 });

  await publish.click();
  const confirm = page.getByRole('dialog').getByRole('button', { name: 'Publish', exact: true });
  if (await confirm.isVisible({ timeout: 10000 }).catch(() => false)) await confirm.click();

  // The click has to do something: build a package, or say in words what the
  // tour still needs. A button that is enabled and then does nothing is the
  // defect this test exists for.
  await expect
    .poll(() => packageRequests.length, { timeout: 40000, message: 'publishing a one-room tour must start an export or say why not' })
    .toBeGreaterThan(0);
});
