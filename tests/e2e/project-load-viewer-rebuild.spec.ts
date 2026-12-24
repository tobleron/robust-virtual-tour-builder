import { test, expect } from '@playwright/test';
import { setupAIObservability, setupAuthentication } from './ai-helper';

/**
 * Loading one project after another in the same session must always end with a
 * live viewer showing the project that was just loaded.
 *
 * This used to fail from the second load onwards: the project-load finalize
 * could run twice for one load, its viewer reset then landed after the scene
 * load had already built the viewer and destroyed it, and the pool dropped
 * armed cleanup timers without cancelling them so they fired later against the
 * next project's viewer. The tour ended with no canvas at all.
 *
 * Both projects here use the same scene id on purpose - scene id is not project
 * identity - and the second project's scene carries a hotspot, so the test
 * proves the viewer is showing the new project's scene rather than a survivor
 * of the previous one.
 */

const hotspot = {
  linkId: 'link-b',
  yaw: 0,
  pitch: 0,
  targetSceneId: 'scene-1',
  target: 'Room B',
  targetYaw: 0,
  targetPitch: 0,
  viewFrame: { yaw: 0, pitch: 0 },
};

test('a second project load replaces the viewer instead of leaving it dead or stale', async ({ page }) => {
  test.setTimeout(300000);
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
  await page.locator('.scene-item').first().waitFor({ timeout: 60000 }).catch(() => {});

  // A real 2:1 texture, built in the page so the test carries no image asset.
  // Each load builds its own panorama: the app revokes cached object URLs when
  // it switches projects, so reusing one across loads is not a real scenario.
  const loadProject = async (sessionId: string, name: string, hotspots: unknown[], color: string) => {
    await page.evaluate(
      async (args) => {
        const canvas = document.createElement('canvas');
        canvas.width = 2048;
        canvas.height = 1024;
        const ctx = canvas.getContext('2d')!;
        ctx.fillStyle = args.color;
        ctx.fillRect(0, 0, 2048, 1024);
        const blob = await new Promise<Blob | null>((resolve) => canvas.toBlob((b) => resolve(b), 'image/jpeg', 0.85));
        const panoUrl = URL.createObjectURL(blob!);
        const scenes = [
          {
            id: 'scene-1',
            name: args.name,
            label: args.name,
            file: panoUrl,
            hotspots: args.hotspots,
            quality: { score: 9.0, stats: { avgLuminance: 120 } },
            colorGroup: '1',
          },
        ];
        const load = (window as any).__VTB_LOAD_SAVED_PROJECT__;
        if (typeof load !== 'function') {
          throw new Error('window.__VTB_LOAD_SAVED_PROJECT__ is not installed');
        }
        await load(args.sessionId, { id: args.sessionId, tourName: args.name, scenes }, args.name);
      },
      { sessionId, name, hotspots, color },
    );
  };

  for (let round = 0; round < 3; round++) {
    await loadProject(`rebuild-a-${round}`, 'Room A', [], '#c0392b');
    await expect(page.locator('#panorama-a canvas, #panorama-b canvas')).toHaveCount(1, { timeout: 60000 });

    await loadProject(`rebuild-b-${round}`, 'Room B', [hotspot], '#2c3e50');
    await expect(page.locator('#panorama-a canvas, #panorama-b canvas')).toHaveCount(1, { timeout: 60000 });
    // Room B's scene carries a hotspot; a surviving Room A viewer would show none.
    await expect(page.locator('[id^="hs-react-"]')).toHaveCount(1, { timeout: 30000 });

    await loadProject(`rebuild-c-${round}`, 'Room A', [], '#c0392b');
    await expect(page.locator('#panorama-a canvas, #panorama-b canvas')).toHaveCount(1, { timeout: 60000 });
    await expect(page.locator('[id^="hs-react-"]')).toHaveCount(0, { timeout: 30000 });
  }
});
