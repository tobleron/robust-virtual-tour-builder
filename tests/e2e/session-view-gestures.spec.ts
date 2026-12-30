import { test, expect } from '@playwright/test';
import path from 'node:path';
import { setupAIObservability, setupAuthentication } from './ai-helper';
import { loadProjectZipAndWait, resetClientState, waitForBuilderShellReady } from './e2e-helpers';

const ZIP = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_sim.vt.zip');

/* The session view is the camera a person left a room at. It has to survive the
   gesture they actually made, not just the one a probe finds convenient:
   - a drag released at the stage edge, which lands on whatever is under the
     pointer rather than on the panorama layer (this was lost when drags moved to
     the document and clicks stayed on the layer);
   - a slow drag from the middle, many small steps;
   - a fast single-move drag.
   Each is read through the active layer's live viewer after mouseup, and the
   away-scene read is asserted to be 0 so "restored" cannot be the camera that
   never moved. */

const readCam = (page: any) => page.evaluate(() => {
  const el = document.querySelector('.panorama-layer.active') as any;
  const v = el && el.__vtbStageHandlers && el.__vtbStageHandlers.viewer;
  return v ? { yaw: v.getYaw(), pitch: v.getPitch() } : { yaw: null, pitch: null };
});

async function openTour(page: any) {
  await setupAIObservability(page);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  await waitForBuilderShellReady(page);
  await loadProjectZipAndWait(page, ZIP, 90000);
  await page.waitForTimeout(3000);
}

async function awayAndBack(page: any) {
  await page.locator('.scene-item').nth(2).click();
  await page.waitForTimeout(2500);
  const away = await readCam(page);
  await page.locator('.scene-item').nth(0).click();
  await page.waitForTimeout(2500);
  const restored = await readCam(page);
  return { away: away.yaw, restored: restored.yaw };
}

test('a drag released at the stage edge keeps the session view', async ({ page }) => {
  test.setTimeout(240000);
  await openTour(page);
  const box = await page.locator('#viewer-stage').boundingBox();
  if (!box) throw new Error('no stage box');
  const y = Math.round(box.y + box.height / 2);
  const startX = Math.round(box.x + box.width / 2 + 220);
  const endX = Math.round(box.x + 30);
  const before = await readCam(page);
  await page.mouse.move(startX, y);
  await page.mouse.down();
  for (let i = 1; i <= 24; i++) {
    await page.mouse.move(Math.round(startX - (startX - endX) * i / 24), y);
    await page.waitForTimeout(45);
  }
  await page.mouse.up();
  const released = await readCam(page);
  const { away, restored } = await awayAndBack(page);
  expect(Math.abs((released.yaw as number) - (before.yaw as number)), 'the edge drag did not move the camera').toBeGreaterThan(1);
  expect(Math.abs(away as number), 'switching scenes did not reset the camera, so the restore proves nothing').toBeLessThan(0.5);
  expect(Math.abs((restored as number) - (released.yaw as number)), 'restored yaw is not the released yaw').toBeLessThan(0.75);
});

test('a slow drag from the middle keeps the session view', async ({ page }) => {
  test.setTimeout(240000);
  await openTour(page);
  const vp = await page.evaluate(() => ({ w: window.innerWidth, h: window.innerHeight }));
  const px = Math.round(vp.w / 2), py = Math.round(vp.h / 2);
  const before = await readCam(page);
  await page.mouse.move(px, py);
  await page.mouse.down();
  for (let i = 1; i <= 24; i++) { await page.mouse.move(px + i * 8, py); await page.waitForTimeout(45); }
  await page.mouse.up();
  const released = await readCam(page);
  const { away, restored } = await awayAndBack(page);
  expect(Math.abs((released.yaw as number) - (before.yaw as number)), 'the drag did not move the camera').toBeGreaterThan(1);
  expect(Math.abs(away as number), 'switching scenes did not reset the camera').toBeLessThan(0.5);
  expect(Math.abs((restored as number) - (released.yaw as number)), 'restored yaw is not the released yaw').toBeLessThan(0.75);
});

test('a fast single-move drag keeps the session view', async ({ page }) => {
  test.setTimeout(240000);
  await openTour(page);
  const vp = await page.evaluate(() => ({ w: window.innerWidth, h: window.innerHeight }));
  const px = Math.round(vp.w / 2), py = Math.round(vp.h / 2);
  const before = await readCam(page);
  await page.mouse.move(px, py);
  await page.mouse.down();
  await page.mouse.move(px + 220, py, { steps: 4 });
  await page.mouse.up();
  const released = await readCam(page);
  const { away, restored } = await awayAndBack(page);
  expect(Math.abs((released.yaw as number) - (before.yaw as number)), 'the drag did not move the camera').toBeGreaterThan(1);
  expect(Math.abs(away as number), 'switching scenes did not reset the camera').toBeLessThan(0.5);
  expect(Math.abs((restored as number) - (released.yaw as number)), 'restored yaw is not the released yaw').toBeLessThan(0.75);
});
