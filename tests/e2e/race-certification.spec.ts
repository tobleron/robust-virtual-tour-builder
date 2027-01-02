import { test, expect } from '@playwright/test';
import { skipUnlessRenderable } from './e2e-helpers';
import path from 'path';
import { setupAIObservability, setupAuthentication } from './ai-helper';
import { loadProjectZipAndWait } from './e2e-helpers';

test.describe('Race Reliability Certification (Task 1504)', () => {
    const fixturePath = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour.vt.zip');

    test.beforeEach(async ({ page }) => {
        await setupAuthentication(page, 'dev-token');
        // 1. Mock Backend with Latency (Chunked Import Flow)
        await page.route('**/api/project/import/init', async route => {
            await route.fulfill({
                status: 200, json: {
                    uploadId: "cert-upload-id",
                    chunkSizeBytes: 1024 * 1024,
                    totalChunks: 1,
                    expiresAtEpochMs: Date.now() + 3600000
                }
            });
        });

        await page.route('**/api/project/import/status/**', async route => {
            await route.fulfill({
                status: 200, json: {
                    receivedChunks: [],
                    nextExpectedChunk: 0,
                    totalChunks: 1,
                    expiresAtEpochMs: Date.now() + 3600000
                }
            });
        });

        await page.route('**/api/project/import/chunk', async route => {
            await route.fulfill({
                status: 200, json: {
                    accepted: true,
                    nextExpectedChunk: 1,
                    receivedCount: 1
                }
            });
        });

        await page.route('**/api/project/import/complete', async route => {
            const jsonResponse = {
                sessionId: "cert-session-id",
                // The importer reads the current project schema (file,
                // hotspots, label). The old legacy shape (fileName, url, links,
                // fov) decoded to zero scenes, so every test in this file waited
                // 20s for scenes that never arrived.
                projectData: {
                    id: 'cert-project',
                    tourName: 'Certification Tour',
                    scenes: Array.from({ length: 10 }, (_, i) => ({
                        id: `scene_${i}`,
                        name: `Scene ${i}`,
                        label: `Scene ${i}`,
                        // A served photo, so the viewer loads instead of failing
                        // on a missing file.
                        file: '/images/DemoTour.png',
                        hotspots: [],
                        quality: { score: 9, stats: { avgLuminance: 120 } },
                        colorGroup: '1',
                    })),
                    version: 1
                }
            };
            await route.fulfill({ status: 200, json: jsonResponse });
        });

        await page.route('**/api/project/*/file/**', async route => {
            await new Promise(resolve => setTimeout(resolve, 100)); // Network delay
            const buffer = Buffer.from('R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7', 'base64');
            await route.fulfill({ status: 200, contentType: 'image/gif', body: buffer });
        });

        await page.route('**/api/telemetry/**', async route => {
            await route.fulfill({ status: 200 });
        });

        await setupAIObservability(page);
        await page.goto('/builder');
        await page.evaluate(() => (window as any).debug?.enable());

        // 2. Initial Load
        await loadProjectZipAndWait(page, fixturePath, 60000);

        // Wait for state to reflect the 10 scenes from mock
        await expect.poll(async () => {
            const state = await page.evaluate(() => (window as any).__RE_STATE__);
            return state?.sceneOrder?.length || 0;
        }, { timeout: 20000 }).toBe(10);

        // Wait for UI to render them
        await expect(page.locator('.scene-item')).toHaveCount(10, { timeout: 10000 });
    });

    test('Rapid Scene Interaction Stress Loop (CPU 6x)', async ({ page }) => {
        test.setTimeout(180000);
        /* This asserts the navigation FSM settles in IdleFsm, and a scene that
           cannot load parks that FSM in ErrorFsm (NavigationFSM: TIMEOUT ->
           ErrorFsm). A runner with no WebGL therefore fails this test for a
           reason that has nothing to do with the app, so the runner is asked
           first. On a runner that can render, a red here is the app. */
        await skipUnlessRenderable(page);
        const client = await page.context().newCDPSession(page);
        await client.send('Emulation.setCPUThrottlingRate', { rate: 6 });

        const sceneItems = page.locator('.scene-item');
        const count = await sceneItems.count();


        for (let i = 0; i < 100; i++) {
            const targetIndex = Math.floor(Math.random() * count);
            // Force click to bypass any interaction locks (we want to stress the state handling, not just the UI gating)
            await sceneItems.nth(targetIndex).click({ force: true });

            // Jitter
            if (i % 3 === 0) {
                await page.waitForTimeout(Math.random() * 20);
            }
        }


        // Assert on real app state, not on log text. window.__debugLogs only
        // wraps console.*, and the app's Logger does not write to console
        // (LoggerConsole has enabled/minLevel/logToConsole, debug off by
        // default), so a predicate looking for TASK_COMPLETED there could never
        // pass whatever the app did. The navigation slice is the real state.
        const settleStart = Date.now();
        await expect.poll(async () => {
            const sample = await page.evaluate(() => {
                const state = (window as any).__RE_STATE__;
                const fsm = state?.navigationState?.navigationFsm;
                // Payload variants serialise as {TAG, _0}; a variant with no
                // payload serialises as its own name, e.g. "IdleFsm".
                const fsmTag = typeof fsm === 'string' ? fsm : (fsm?.TAG ?? null);
                const inFlight =
                    fsmTag === 'Preloading' || fsmTag === 'Transitioning' || fsmTag === 'Stabilizing';
                const isBusy = (window as any).OperationLifecycle?.isBusy({ type: 'Navigation' });
                return { inFlight, isBusy: isBusy === true, fsmTag };
            });
            return sample;
        // Measured after the 100-click loop: settled in 1.4-2.4s, with the loop
        // itself taking ~55s under 6x CPU throttle. The wait is generous for
        // that throttled environment; the assertion is the exact settled state.
        }, { timeout: 75000, intervals: [250] })
            .toEqual({ inFlight: false, isBusy: false, fsmTag: 'IdleFsm' });
        console.log('RC90 settle ms=' + (Date.now() - settleStart));

        // This used to count STALE_TASK_IGNORED lines in window.__debugLogs.
        // That could never pass: the helper only wraps console.*, and the app's
        // Logger writes to console only when LoggerConsole.enabled is set, which
        // is Constants.isDebugBuild() and therefore off in the build the e2e
        // suite serves. Measured on this sha: __debugLogs stayed empty for the
        // whole run (logCount 0). Assert what the race handling has to produce
        // in the app instead: one settled scene, consistently displayed.
        const settled = await page.evaluate(() => {
            const state = (window as any).__RE_STATE__;
            const order: string[] = state?.sceneOrder ?? [];
            const activeIndex = state?.activeIndex ?? -1;
            const activeId = order[activeIndex] ?? null;
            return { order: order.length, activeIndex, activeId };
        });
        expect(settled.order).toBeGreaterThan(0);
        expect(settled.activeIndex).toBeGreaterThanOrEqual(0);
        expect(settled.activeIndex).toBeLessThan(settled.order);
        expect(settled.activeId).not.toBeNull();

        await expect(page.locator('#viewer-stage')).toBeVisible();
        await expect(page.locator('text=/Something went wrong/i')).not.toBeVisible();
    });

    test('Ambient Thumbnail Generation Contention during Navigation', async ({ page }) => {
        const isAmbientBusy = await page.evaluate(() => {
            return (window as any).OperationLifecycle?.isBusy({ type: 'ThumbnailGeneration' });
        });


        const sceneItems = page.locator('.scene-item');

        for (let i = 0; i < 20; i++) {
            await sceneItems.nth(i % 5).click({ force: true });
            await page.waitForTimeout(200);
        }

        await expect.poll(async () => {
            const navBusy = await page.evaluate(() => (window as any).OperationLifecycle?.isBusy({ type: 'Navigation' }));
            return navBusy === false;
        }, { timeout: 20000 }).toBeTruthy();

        await expect(page.locator('#viewer-stage')).toBeVisible();
    });
});
