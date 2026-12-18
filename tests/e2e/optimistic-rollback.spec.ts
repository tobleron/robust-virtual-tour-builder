import { test, expect } from '@playwright/test';
import path from 'path';
import { setupAIObservability, setupAuthentication } from './ai-helper';

test.describe('Optimistic Update Rollback', () => {
  const desktopPath = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour.vt.zip');

  test.beforeEach(async ({ page }) => {
    await setupAuthentication(page, 'dev-token');
    await setupAIObservability(page);

    // Mock project import
    await page.route('**/api/project/import', async (route) => {
      const scenes = [
        {
          id: 'scene-0',
          name: 'Scene 0',
          file: 'images/image.jpg',
          hotspots: [{ 
            linkId: 'l-0', 
            yaw: 0, 
            pitch: 0, 
            target: 'Scene 1',
            isAutoForward: false, // Link-level (new architecture)
          }],
          category: 'outdoor',
          floor: 'ground',
          label: 'Scene 0',
          isAutoForward: false, // Scene-level (legacy, will be migrated)
        },
        {
          id: 'scene-1',
          name: 'Scene 1',
          file: 'images/image.jpg',
          hotspots: [],
          category: 'outdoor',
          floor: 'ground',
          label: 'Scene 1',
          isAutoForward: false,
        }
      ];

      await route.fulfill({
        status: 200,
        contentType: 'application/json',
        body: JSON.stringify({
          sessionId: 'optimistic-import-session',
          projectData: {
            tourName: 'Optimistic Test Tour',
            scenes,
          },
        }),
      });
    });

    // Mock image file requests to prevent load errors
    await page.route('**/api/project/*/file/*', async (route) => {
      // Return a 1x1 pixel transparent gif or just 200 OK
      await route.fulfill({
        status: 200,
        contentType: 'image/jpeg',
        body: Buffer.from('ffd8ffe000104a46494600010101004800480000ffdb004300ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffdb004301ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffc00011080001000103012200021101031101ffc4001f0000010501010101010100000000000000000102030405060708090a0bffc400b5100002010303020403050504040000017d01020300041105122131410613516107227114328191a1082342b1c11552d1f02433627282090a161718191a25262728292a3435363738393a434445464748494a535455565758595a636465666768696a737475767778797a838485868788898a92939495969798999aa2a3a4a5a6a7a8a9aaf0f1f2f3f4f5f6f7f8f9faffc4001f0100030101010101010101010000000000000102030405060708090a0bffc400b51100020102040403040705040400010277000102031104052131061241510761711322328108144291a1b1c109233352f0156272d10a162434e125f11718191a262728292a35363738393a434445464748494a535455565758595a636465666768696a737475767778797a838485868788898a92939495969798999aa2a3a4a5a6a7a8a9aaf0f1f2f3f4f5f6f7f8f9faffda000c03010002110311003f00bf00', 'hex')
      });
    });

    // Mock health check
    await page.route('**/health*', async (route) => {
      await route.fulfill({ status: 200, body: 'OK' });
    });

    // Mock media processing
    await page.route('**/api/media/process-full', async (route) => {
         await route.fulfill({
            status: 200,
            contentType: 'application/json',
            body: JSON.stringify({
              success: true,
              metadata: { width: 1000, height: 500 }
            }),
          });
    });

    await page.goto('/builder');
    await page.evaluate(async () => {
      localStorage.clear();
      sessionStorage.clear();
      const dbs = await window.indexedDB.databases();
      dbs.forEach((db) => { if (db.name) window.indexedDB.deleteDatabase(db.name); });
    });
    await page.reload();
    const fileInput = page.locator('input[type="file"][accept*=".zip"]');
    await fileInput.setInputFiles(desktopPath);
    // A zip import opens the project directly; the Start Building summary modal
    // belongs to the image-upload path, so dismiss it when it appears and assert
    // the state the user actually ends up in: a loaded project with scenes.
    const startBtn = page.getByRole('button', { name: /Start Building|Close/i }).first();
    if (await startBtn.isVisible({ timeout: 5000 }).catch(() => false)) {
      await startBtn.click();
    }
    await expect(page.locator('.scene-item').first()).toBeVisible({ timeout: 60000 });

    // A modal left open by whatever ran before this spec (the recovery prompt
    // for an interrupted operation is the usual one) blocks clicks on the
    // sidebar. A user dismisses it, so the test does the same before it starts.
    const overlay = page.locator('#modal-container .modal-overlay');
    if (await overlay.isVisible({ timeout: 2000 }).catch(() => false)) {
      const dismiss = page
        .getByRole('button', { name: /Discard|Close|Cancel|Dismiss|Continue/i })
        .first();
      if (await dismiss.isVisible().catch(() => false)) {
        await dismiss.click();
      }
      await overlay.waitFor({ state: 'hidden', timeout: 10000 }).catch(() => {});
    }
  });

  test('scene deletion is undoable and restores the scene', async ({ page }) => {
    // Scene deletion is not a save-then-rollback round trip: the scene goes at
    // once and the app keeps it recoverable through the undo toast
    // ("Scene deleted. Press U to undo.", src/components/Sidebar/
    // SidebarSceneActions.res), saving the deletion only after the undo window
    // closes. So the behaviour to hold down is delete, then undo, then the
    // scene is back.
    const sceneItems = page.locator('.scene-item');
    await expect(sceneItems.first()).toBeVisible({ timeout: 10000 });
    const initialCount = await sceneItems.count();
    expect(initialCount).toBeGreaterThan(0);

    await sceneItems.first().locator('button[aria-label^="Actions for"]').click();
    await page.getByText('Remove Scene').click();

    await expect(sceneItems).toHaveCount(initialCount - 1, { timeout: 10000 });
    await expect(page.getByText('Scene deleted. Press U to undo.')).toBeVisible({ timeout: 5000 });

    await page.getByRole('button', { name: 'Undo' }).click();

    await expect(page.getByText('Scene deletion undone')).toBeVisible({ timeout: 5000 });
    await expect(sceneItems).toHaveCount(initialCount, { timeout: 10000 });
  });

});

/* The hotspot flow needs a real project. The mocked import above answers every
panorama request with a 1x1 image, the viewer never becomes ready, and the app
keeps navigation busy, which is exactly the state the stage handler refuses a
hotspot click in. So this one loads a real package with no mocks. */
test.describe('Optimistic Update Rollback (real project)', () => {
  test.beforeEach(async ({ page }) => {
    await setupAuthentication(page, 'dev-token');
    await setupAIObservability(page);
    await page.goto('/builder');
    await page.evaluate(async () => {
      localStorage.clear();
      sessionStorage.clear();
      const dbs = await window.indexedDB.databases();
      dbs.forEach((db) => { if (db.name) window.indexedDB.deleteDatabase(db.name); });
    });
    await page.reload();
    const project = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_sim.vt.zip');
    await page.locator('input[type="file"][accept*=".zip"]').setInputFiles(project);
    await expect(page.locator('.scene-item').first()).toBeVisible({ timeout: 90000 });

    // Opening a project can leave a modal over the builder, and a modal in
    // #modal-container swallows every click on the viewer. In CI the one that
    // shows up here is the Project Validation Summary (Continue), and the
    // recovery prompt for an interrupted operation is the other. A user closes
    // it before touching the toolbar, so the test does the same.
    const dialog = page.locator('#modal-container .modal-overlay');
    if (await dialog.isVisible({ timeout: 5000 }).catch(() => false)) {
      const dismiss = dialog
        .getByRole('button', { name: /Continue|Close|Dismiss|Discard|Start Building/i })
        .first();
      if (await dismiss.isVisible().catch(() => false)) {
        await dismiss.click();
      }
      await dialog.waitFor({ state: 'hidden', timeout: 10000 }).catch(() => {});
    }
  });

  test('hotspot creation rolls back when the save fails', async ({ page }) => {
    // A user adds a link with the Add Link control and then clicks in the
    // panorama where the hotspot belongs; that click opens the destination
    // picker (LinkEditorLogic.handleStageClick). The old test reached for a link
    // icon class the control never had, then for a modifier-click shortcut that
    // a synthetic mouse event does not deliver.
    await page.route('**/api/project/save*', async route => {
      await route.fulfill({ status: 500, body: JSON.stringify({ error: 'Save failed' }) });
    });

    const addLink = page.getByRole('button', { name: 'Add Link' });
    await expect(addLink).toBeEnabled({ timeout: 20000 });
    await addLink.click();
    await expect(page.getByRole('button', { name: 'Close Link Mode' })).toBeVisible({ timeout: 10000 });

    // The stage handler refuses the click while either navigation field is
    // busy, so wait for both before clicking.
    await page.waitForFunction(
      () => {
        // @ts-ignore
        const nav = window.store.getState()?.navigationState;
        const idleFsm = nav?.navigationFsm === 'IdleFsm' || nav?.navigationFsm?.TAG === 0;
        const idleNav = nav?.navigation === 'Idle' || nav?.navigation?.TAG === 0;
        return idleFsm && idleNav;
      },
      undefined,
      { timeout: 30000 },
    );

    const stage = page.locator('#viewer-stage');
    const box = await stage.boundingBox();
    expect(box).not.toBeNull();
    await page.keyboard.down('Alt');
    await page.mouse.click(box!.x + box!.width / 2, box!.y + box!.height / 2);
    await page.keyboard.up('Alt');

    await expect(page.getByText('Link Destination')).toBeVisible({ timeout: 20000 });

    const select = page.locator('select#link-target');
    await expect(select.locator('option')).not.toHaveCount(1);
    await select.selectOption({ index: 1 });
    await page.getByText('Save Link').click();

    await expect(page.locator('text=/Changes have been reverted/i')).toBeVisible({ timeout: 15000 });
  });
});
