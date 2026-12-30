import { test, expect } from '@playwright/test';
import path from 'path';
import { fileURLToPath } from 'url';
import { setupAIObservability, setupAuthentication } from './ai-helper';
import { uploadImageAndWaitForSceneCount, openLinkModalAt } from './e2e-helpers';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const FIXTURES_DIR = path.join(__dirname, 'fixtures');
const IMAGE_PATH_1 = path.join(FIXTURES_DIR, 'image.jpg');
const IMAGE_PATH_2 = path.join(FIXTURES_DIR, 'image2.jpg');
const IMAGE_PATH_3 = path.join(FIXTURES_DIR, 'image3.jpg');

async function setupThreeScenes(page) {
    await uploadImageAndWaitForSceneCount(page, IMAGE_PATH_1, 1, 30000);
    await uploadImageAndWaitForSceneCount(page, IMAGE_PATH_2, 2, 30000);
    await uploadImageAndWaitForSceneCount(page, IMAGE_PATH_3, 3, 30000);

    // Link Scene 1 -> Scene 2
    await page.locator('.scene-item').nth(0).click();
    await page.waitForSelector('#panorama-a.active', { state: 'visible' });
    const box = await page.locator('#viewer-stage').boundingBox();
    const centerX = Math.round(box!.width / 2);
    const centerY = Math.round(box!.height / 2);

    // openLinkModalAt waits for the dialog. Alt+clicking the stage opens it in
    // one step; selecting a destination before it is on screen is what the old
    // version of this helper did, and it raced the modal.
    await openLinkModalAt(page, centerX, centerY);
    await page.selectOption('#link-target', { index: 1 }); // Scene 2
    await page.getByRole('button', { name: 'Save Link' }).click();
    await expect(page.getByText('Link Destination')).toBeHidden();

    // The link reached the project: the viewer renders it as a hotspot, and the
    // visual pipeline draws a node for it (derived from the link graph).
    await expect(page.locator('[id^="hs-react-"]')).toHaveCount(1, { timeout: 15000 });
    await expect(page.locator('.pipeline-node')).toHaveCount(2, { timeout: 15000 });

    // Link Scene 2 -> Scene 3
    await page.locator('.scene-item').nth(1).click();
    await page.waitForTimeout(1000);
    await openLinkModalAt(page, centerX, centerY);
    await page.selectOption('#link-target', { index: 2 }); // Scene 3
    await page.getByRole('button', { name: 'Save Link' }).click();
    await expect(page.getByText('Link Destination')).toBeHidden();
    await expect(page.locator('[id^="hs-react-"]')).toHaveCount(1, { timeout: 15000 });
}

test.describe('Feature Deep Dive & Comprehensive Tests', () => {
    test.beforeEach(async ({ page }) => {
        await setupAIObservability(page);
        await setupAuthentication(page, 'dev-token');
        await page.goto('/builder');
        await page.evaluate(async () => {
            localStorage.clear();
            sessionStorage.clear();
            const dbs = await window.indexedDB.databases();
            dbs.forEach(db => { if (db.name) window.indexedDB.deleteDatabase(db.name); });
        });
        await page.reload();
    });

    test('6.1: Reordering - a scene moves to another position in the tour', async ({ page }) => {
        test.setTimeout(180000);
        await setupThreeScenes(page);

        // The visual pipeline has no drag handlers (VisualPipelineNode/Graph/Tracks
        // contain none) and no .drop-zone, which is what the old version of this
        // test dragged onto. Reordering lives in the sidebar: the row is draggable
        // and its dragger opens the reorder dialog (SceneItem.res, SceneListSupport).
        const order = () =>
            page.evaluate(() => ((window as any).__RE_STATE__?.sceneOrder ?? []) as string[]);

        const rows = page.locator('.scene-item');
        await expect(rows).toHaveCount(3);
        const before = await order();
        expect(before).toHaveLength(3);

        // The reorder handle swallows a double-click while a scene switch is
        // still settling: the previous step left scene 2 active, so the first
        // click on this row navigates and the double-click never lands. Select
        // the row first, the way a person does, then ask for the position.
        await rows.nth(0).click();
        await page.waitForTimeout(1500);
        await rows.nth(0).locator('.scene-item-dragger').dblclick();

        const dialog = page.locator('[role="dialog"]').filter({ hasText: 'Reorder Scene' });
        await expect(dialog).toBeVisible({ timeout: 15000 });
        await dialog.locator('#scene-reorder-target-select').selectOption('2'); // Position 3
        await dialog.getByRole('button', { name: 'Confirm', exact: true }).click();

        // Actions.ReorderScenes(from, to) removes the scene and reinserts it at the
        // target position, so moving the first of three to position 3 gives 2, 3, 1.
        await expect
            .poll(order, { timeout: 15000 })
            .toEqual([before[1], before[2], before[0]]);
    });

    test('6.2: Visual Pipeline - one node per room and no route edit from the picture', async ({ page }) => {
        test.setTimeout(180000);
        await setupThreeScenes(page);

        // The pipeline is a scene map, not a route view: three rooms, three
        // nodes, whatever the links are. Its nodes carry scene ids
        // ("pipeline-node-scene_<hash>"), measured 8:51pm.
        const nodes = page.locator('.pipeline-node');
        expect(await nodes.count()).toBe(3);

        const timeline = () =>
            page.evaluate(() => (((window as any).__RE_STATE__?.timeline ?? []) as { id: string }[]).map(t => t.id));
        const before = await timeline();
        expect(before.length, 'the fixture should give the route two steps').toBe(2);

        // Right-clicking a node must not edit the route: the picture shows rooms,
        // so a control there cannot mean "remove this step".
        page.on('dialog', dialog => dialog.accept());
        await nodes.first().click({ button: 'right' });
        await page.waitForTimeout(1000);

        await expect(nodes).toHaveCount(3, { timeout: 10000 });
        expect(await timeline(), 'right-clicking a pipeline node changed the route').toEqual(before);
    });

    test('6.3: Metadata Sync - Rename & Label Propagation', async ({ page }) => {
        test.setTimeout(180000);
        await setupThreeScenes(page);

        // Rename first scene
        const sceneItem = page.locator('.scene-item').first();
        await sceneItem.click();

        // The name field only exists while the row is in rename mode, and the
        // chip that opens it is offered only on an unnamed active row. The route
        // every row has is its Actions menu.
        await sceneItem.getByRole('button', { name: /^Actions for / }).click();
        await page.getByRole('menuitem', { name: /Name this room/i }).click();
        const renameInput = page.getByTestId('scene-room-name-input').first();
        await renameInput.fill('Grand Entrance');
        await renameInput.press('Enter');

        // Verify label in Viewer HUD. The HUD renders the room number and the
        // name as two spans ("# 1" and "Grand Entrance"), so textContent reads
        // "# 1Grand Entrance"; assert the name span rather than that join.
        await expect(page.locator('#v-scene-persistent-label .viewer-persistent-label-seq')).toHaveText('# 1', { timeout: 10000 });
        await expect(page.locator('#v-scene-persistent-label .viewer-persistent-label-name')).toHaveText('Grand Entrance', { timeout: 10000 });

        // Verify the pipeline node carries the same name. The pipeline's hover
        // reveal is a thumbnail, not a text tooltip (VisualPipelineChrome), and
        // the name it carries is the scene's file name, so that is what to read.
        const pipelineNode = page.locator('.pipeline-node').first();
        await pipelineNode.hover();
        // Reveal is intentionally delayed to avoid hover flicker.
        await page.waitForTimeout(650);
        // The name reaches the file name, so the label appears with underscores:
        // "001_Grand_Entrance.webp preview".
        await expect(page.locator('.pipeline-global-tooltip .tooltip-thumb')).toHaveAttribute('alt', /Grand_Entrance/);
    });

    test('6.4: Floor Navigation - Metadata Persistence', async ({ page }) => {
        test.setTimeout(180000);
        await setupThreeScenes(page);

        await page.locator('.scene-item').first().click();

        // Select Floor 1 (+1)
        const floorNav = page.locator('#viewer-floor-nav');
        const floorOneBtn = floorNav.getByRole('button', { name: '+1' });
        await floorOneBtn.click();

        // Verify notification
        await expect(page.locator('text=/Floor: First Floor/i')).toBeVisible();

        // Refresh and verify persistence
        await page.reload();
        await expect(page.locator('.scene-item').first()).toBeVisible();
        await page.locator('.scene-item').first().click();

        /* The active floor control is marked by the app's own state class,
           viewer-control--active (FloorNavigation.res:57), not by a colour
           utility. The colour assertion pinned a style that the control no
           longer uses, so it failed on a floor that had in fact persisted. */
        await expect(floorOneBtn).toHaveClass(/viewer-control--active/);
    });

    test('6.5: Accessibility - ESC Key Resilience', async ({ page }) => {
        await setupThreeScenes(page);

        // 1. Enter Linking Mode
        await page.locator('.scene-item').first().click();
        const addLinkBtn = page.getByRole('button', { name: /Add Link/i });
        await addLinkBtn.click();
        // Entering link mode is announced by the "Linking mode ON" toast
        // (src/components/UtilityBar.res); the old "Link Mode: Choose
        // Destination" copy is not in the app any more.
        await expect(page.getByText('Linking mode ON')).toBeVisible();

        // 2. Press ESC
        await page.keyboard.press('Escape');

        // 3. Verify Modal and Overlay are gone
        await expect(page.getByText('Linking mode ON')).toBeHidden();
        await expect(page.locator('.interaction-lock-overlay')).not.toBeVisible();

        // Ensure "Add Link" button is enabled again
        await expect(addLinkBtn).toBeEnabled();
    });
});
