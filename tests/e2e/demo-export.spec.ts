import { test, expect } from '@playwright/test';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import {
  loadProjectZipAndWait,
  resetClientState,
  setupAuthentication,
  waitForBuilderShellReady,
} from './e2e-helpers';

// Produces the public demo tour from the patched builder: load the demo project
// fixture, run the real Publish flow, and keep the standalone HTML for the
// artifact upload. The fixture is the corridor -> kitchen -> corridor -> living
// room tour built from public Poly Haven scenes; it carries no session, account
// or user data.
const FIXTURE = path.resolve(process.cwd(), 'tests/e2e/fixtures/demo_repeat_corridor.vt.zip');
const OUT_DIR = path.resolve(process.cwd(), 'demo-export');

test('demo tour exports as one standalone file', async ({ page }) => {
  test.setTimeout(600000);
  fs.mkdirSync(OUT_DIR, { recursive: true });

  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await waitForBuilderShellReady(page);
  await loadProjectZipAndWait(page, FIXTURE, 180000);

  const publish = page.getByRole('button', { name: 'Publish Tour' });
  await expect(publish).toBeEnabled({ timeout: 90000 });
  await publish.click();

  const dialog = page.getByRole('dialog');
  const standaloneLabel = dialog.locator('label', { hasText: 'Standalone HTML' });
  if (await standaloneLabel.count()) {
    const checkbox = standaloneLabel.locator('input[type="checkbox"]').first();
    if (await checkbox.count()) {
      if (!(await checkbox.isChecked())) await checkbox.check();
    }
  }

  const downloadPromise = page.waitForEvent('download', { timeout: 300000 });
  await dialog.getByRole('button', { name: 'Publish', exact: true }).click();
  const download = await downloadPromise;
  expect(await download.failure()).toBeNull();

  const zipPath = path.join(OUT_DIR, 'export.zip');
  await download.saveAs(zipPath);
  expect(fs.statSync(zipPath).size).toBeGreaterThan(100000);

  execFileSync('unzip', ['-o', '-q', zipPath, 'desktop/index.html', '-d', OUT_DIR]);
  const desktopHtml = path.join(OUT_DIR, 'desktop/index.html');
  expect(fs.existsSync(desktopHtml)).toBe(true);
  const html = fs.readFileSync(desktopHtml, 'utf8');

  // The failure this guards: the standalone page must not need a sibling libs/
  // folder, and it must carry the bundled viewer library and its licence notice.
  expect(html).not.toContain('href="./libs/pannellum.css"');
  expect(html).not.toContain('src="./libs/pannellum.js"');
  expect(html).toContain('pannellum');
  expect(html.toLowerCase()).toContain('mit license');

  fs.copyFileSync(desktopHtml, path.join(OUT_DIR, 'tour-demo.html'));
});
