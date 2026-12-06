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

async function globalSetup(config: FullConfig) {
  const { baseURL } = config.projects[0].use;
  void baseURL;

  await waitForBackend();
  await ensureLocalOwner();
}

export default globalSetup;
