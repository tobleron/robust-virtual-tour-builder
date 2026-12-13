import { type FullConfig } from '@playwright/test';

const BACKEND_URL = 'http://localhost:8080';

async function waitForBackend(): Promise<void> {
  const maxRetries = 60; // 5 minutes (5s * 60)
  for (let i = 0; i < maxRetries; i++) {
    try {
      const response = await fetch(`${BACKEND_URL}/health`);
      if (response.ok) {
        return;
      }
    } catch (e) {
      // Ignore connection refused
    }
    await new Promise(resolve => setTimeout(resolve, 5000));
  }

  // Don't fail global setup, let tests fail if they must, or throw?
  // If we throw, tests won't run.
  console.error('Global Setup: Backend failed to start within timeout.');
  throw new Error('Backend failed to start within timeout.');
}

/**
 * A fresh install has no owner account, and the app redirects every page to
 * /setup until one exists. A CI runner starts from exactly that state, so the
 * suite used to measure the setup form instead of the builder ("Sidebar not
 * found ... Current URL: http://localhost:3000/setup").
 *
 * Creating the local owner here is the same call the setup form makes, from a
 * loopback request, which the backend allows without a setup token. When an
 * owner already exists (a developer's machine, a warm database) the status says
 * setup is done and this does nothing.
 */
async function ensureLocalOwner(): Promise<void> {
  const statusResponse = await fetch(`${BACKEND_URL}/api/auth/setup/status`);
  if (!statusResponse.ok) {
    console.warn(`Global Setup: setup status returned ${statusResponse.status}; skipping owner bootstrap.`);
    return;
  }

  const status = (await statusResponse.json()) as { setupRequired?: boolean };
  if (!status.setupRequired) {
    return;
  }

  const response = await fetch(`${BACKEND_URL}/api/auth/setup/bootstrap`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      email: 'e2e@local.test',
      username: 'e2e-owner',
      password: 'e2e-local-password',
      displayName: 'E2E Owner',
    }),
  });

  if (!response.ok) {
    const body = await response.text();
    throw new Error(`Global Setup: local owner bootstrap failed (${response.status}): ${body}`);
  }

  console.log('Global Setup: created the local owner account for the e2e run.');
}

/**
 * Warm the dev server once before the first test. The dev stack compiles
 * chunks on demand, so the first spec in a shard used to pay that cost inside
 * its own waits and time out looking for the sidebar on a page that had not
 * finished rendering. One throwaway page load moves that cost here.
 */
async function warmBuilder(config: FullConfig): Promise<void> {
  const baseURL = config.projects[0]?.use?.baseURL ?? 'http://localhost:3000';
  const { chromium } = await import('@playwright/test');
  let browser;
  try {
    browser = await chromium.launch();
    const context = await browser.newContext();
    // Without a session the builder redirects to sign-in, which has no sidebar
    // and warms nothing. This is the same setup the specs use.
    await context.route('**/api/auth/me', route =>
      route.fulfill({
        status: 200,
        contentType: 'application/json',
        body: JSON.stringify({ authenticated: true, user: { id: 'e2e', email: 'test@e2e.local', name: 'E2E Test User' } }),
      }),
    );
    await context.addInitScript(() => {
      window.localStorage.setItem('auth_token', 'dev-token');
      document.cookie = 'auth_token=dev-token; path=/; SameSite=Strict';
    });
    const page = await context.newPage();
    await page.goto(`${baseURL}/builder`, { waitUntil: 'domcontentloaded', timeout: 60000 });
    await page.waitForSelector('#sidebar', { timeout: 60000 });
    console.log('Global Setup: builder shell warmed.');
  } catch (error) {
    // A warm-up that cannot run must not stop the suite; the specs report it.
    console.warn(`Global Setup: warm-up skipped (${String(error).slice(0, 120)}).`);
  } finally {
    await browser?.close().catch(() => undefined);
  }
}

async function globalSetup(config: FullConfig) {
  await waitForBackend();
  await ensureLocalOwner();
  await warmBuilder(config);
}

export default globalSetup;
