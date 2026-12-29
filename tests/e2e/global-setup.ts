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

  console.error('Global Setup: Backend failed to start within timeout.');
  throw new Error('Backend failed to start within timeout.');
}

/**
 * The backend answering directly is not the same as the stack the tests use
 * answering. The app talks to the dev server, which proxies to the backend, and
 * when those two disagree about the port every request comes back 504 while
 * /health on the backend itself is fine. That is exactly how one afternoon of
 * runs was spent: setup created the owner account, then every spec waited out
 * its own timeout against a dead proxy, and the run read as sixty app failures.
 *
 * So check the path the browser takes, through the frontend, and fail here in
 * seconds. A run whose global setup did not get a working stack is a harness
 * failure, not a test result.
 */
async function assertProxiedApiAnswers(): Promise<void> {
  const proxied = 'http://localhost:3000/api/health';
  const deadline = Date.now() + 60 * 1000;
  let lastStatus = 0;
  while (Date.now() < deadline) {
    try {
      const response = await fetch(proxied);
      lastStatus = response.status;
      if (response.ok) {
        return;
      }
    } catch (e) {
      lastStatus = 0;
    }
    await new Promise(resolve => setTimeout(resolve, 2000));
  }
  throw new Error(
    `Global Setup: the dev server's ${proxied} did not answer (last status ${lastStatus}). ` +
      `The backend answers ${BACKEND_URL}/health directly, so the dev server is proxying /api ` +
      `somewhere else - check DEV_BACKEND_ORIGIN in rsbuild.config.mjs against the port the ` +
      `backend listens on. This is a harness failure, not a test result.`,
  );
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

async function globalSetup(_config: FullConfig) {
  await waitForBackend();
  await ensureLocalOwner();
  await assertProxiedApiAnswers();
}

export default globalSetup;
