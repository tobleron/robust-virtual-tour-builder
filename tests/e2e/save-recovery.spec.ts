import { expect, test } from '@playwright/test';
import { setupAIObservability } from './ai-helper';
import { resetClientState, setupAuthentication, waitForBuilderShellReady } from './e2e-helpers';

const PROJECT_ID = 'test-tour-linked';

/* The late-clear case: an outage long enough that the breaker opens and the
   badge settles on "Not saved - server not responding", then the server comes
   back and nobody touches anything. The tour used to stay unsaved for the rest
   of the session: the retry loop asked the breaker's stored state, which never
   changes on its own, and the one probe that could have reopened it was claimed
   and never released. */
test('the save comes back on its own after the breaker has opened', async ({ page }) => {
  test.setTimeout(220000);
  await setupAIObservability(page);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });

  const log: string[] = [];
  const t0 = Date.now();
  page.on('request', req => {
    if (req.url().includes('/api/project/snapshot')) log.push(`${Math.round((Date.now() - t0) / 100) / 10} req`);
  });
  page.on('response', res => {
    if (res.url().includes('/api/project/snapshot')) log.push(`${Math.round((Date.now() - t0) / 100) / 10} res${res.status()}`);
  });

  let failing = true;
  await page.route(url => url.pathname.includes('/api/project/snapshot'), async route => {
    if (failing) {
      await route.fulfill({ status: 500, contentType: 'application/json', body: '{"error":"injected"}' });
    } else {
      await route.continue();
    }
  });

  await page.goto(`/builder?projectId=${PROJECT_ID}`);
  await waitForBuilderShellReady(page);
  await page.waitForTimeout(8000);

  const badge = page.getByTestId('save-status');
  const nameInput = page.locator('#project-name-input');
  await nameInput.fill('Recovery Check');
  await nameInput.blur();

  // The breaker has to be open and the badge settled before the fault clears.
  await expect(badge).toContainText('server not responding', { timeout: 60000 });
  console.log('RECOVERY settled at', Math.round((Date.now() - t0) / 100) / 10, 's');

  failing = false;
  const clearedAt = log.length;
  console.log('RECOVERY cleared at', Math.round((Date.now() - t0) / 100) / 10, 's');

  // No clicks: the app has to find its way back by itself.
  await expect(badge).toContainText('All changes saved', { timeout: 90000 });
  const after = log.slice(clearedAt);
  console.log('RECOVERY after clear:', JSON.stringify(after));
  expect(after.some(entry => entry.endsWith('res200'))).toBe(true);
  console.log('RECOVERY recovered at', Math.round((Date.now() - t0) / 100) / 10, 's');
});
