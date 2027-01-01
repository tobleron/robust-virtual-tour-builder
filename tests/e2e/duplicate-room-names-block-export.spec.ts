import { test, expect } from '@playwright/test';
import path from 'path';
import { setupAIObservability } from './ai-helper';
import { loadProjectZipAndWait, resetClientState, setupAuthentication, waitForBuilderShellReady } from './e2e-helpers';

// Two rooms that resolve to one image name. A package names each room's image
// after the room's name, which the import derives from "<sequence>_<label>.webp",
// so a collision needs two rooms with the same sequence id and the same label -
// that is what this fixture carries. Two rooms would then share one image: one
// would show the other's picture, or one would overwrite the other. The export
// has to refuse and say why.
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

  /* The names the exporter will actually see. Importing normalises a room's name
     to "<sequence>_<label>.webp", so the name inside the fixture is not the name
     the export check reads: two rooms both called Kitchen in the package come out
     as 1_Scene 1.webp and 2_Scene 2.webp, and nothing collides. This prints the
     rooms as the app holds them, so a run that uploads anyway says which names it
     decided on instead of leaving the next reader to guess. */
  const dupDiag = await page.evaluate(() => {
    const s = (window as any).__RE_STATE__;
    const inv = s?.inventory;
    const entries = inv ? (inv.values ? Array.from(inv.values) : Object.values(inv)) : [];
    return {
      tourName: s?.tourName ?? null,
      rooms: (entries as any[]).map(e => ({
        id: e?.scene?.id ?? null,
        name: e?.scene?.name ?? null,
        label: e?.scene?.label ?? null,
        seq: e?.scene?.sequenceId ?? null,
      })),
    };
  });
  console.log('DUP_DIAG ' + JSON.stringify(dupDiag));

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
