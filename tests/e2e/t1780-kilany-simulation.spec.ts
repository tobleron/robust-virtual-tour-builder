import { test, expect } from '@playwright/test';
import path from 'path';
import { fileURLToPath } from 'url';
import { setupAuthentication } from './ai-helper';
import { loadProjectZipAndWait } from './e2e-helpers';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const KILANY_ZIP_PATH = path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_sim.vt.zip');

test.describe('T1780: Kilany Project Simulation', () => {
  test.beforeEach(async ({ page }) => {
    await setupAuthentication(page, 'dev-token');
    await page.goto('/builder');

    // Clear state
    await page.evaluate(async () => {
      localStorage.clear();
      sessionStorage.clear();
      const dbs = await window.indexedDB.databases();
      dbs.forEach(db => { if (db.name) window.indexedDB.deleteDatabase(db.name); });
    });
    await page.reload();

    // Load kilany project
    await loadProjectZipAndWait(page, KILANY_ZIP_PATH, 60000);
  });

  test('should advance through multiple scenes without double-advancing', async ({ page }) => {
    test.setTimeout(120000);

    // Start simulation
    const simBtn = page.locator('#viewer-utility-bar button:has([class*="lucide-play"])');
    await expect(simBtn).toBeVisible();
    await simBtn.click();

    const stopBtn = page.locator('#viewer-utility-bar button:has([class*="lucide-square"])');
    await expect(stopBtn).toBeVisible();

    // A transition takes seven to nine seconds locally, so wait for the walk
    // to start instead of assuming it fits in a fixed sampling budget.
    const initialIndex: number = await page.evaluate(() => (window as any).__RE_STATE__?.activeIndex ?? -1);
    await page.waitForFunction(
      (startIndex) => ((window as any).__RE_STATE__?.activeIndex ?? -1) !== startIndex,
      initialIndex,
      { timeout: 60000 }
    );

    // Collect state snapshots
    const snapshots: Array<{
      time: number;
      activeIndex: number;
      visitedLinkIds: string[];
    }> = [];

    // Poll state every 1s for 30 seconds
    for (let i = 0; i < 30; i++) {
      const snapshot = await page.evaluate(() => {
        const state = (window as any).__RE_STATE__;
        return {
          time: Date.now(),
          activeIndex: state?.activeIndex ?? -1,
          visitedLinkIds: state?.simulation?.visitedLinkIds ?? [],
        };
      });
      snapshots.push(snapshot);
      await page.waitForTimeout(1000);
    }

    // Stop simulation if it has not already finished on its own
    if (await stopBtn.isVisible().catch(() => false)) {
      await stopBtn.click();
    }

    // Analyze results
    console.log('=== T1780 Kilany Simulation Results ===');
    const uniqueIndices = new Set(snapshots.map(s => s.activeIndex));
    console.log(`Unique scenes visited: ${[...uniqueIndices].sort((a, b) => a - b).join(', ')}`);
    console.log(`Total unique scenes: ${uniqueIndices.size}`);

    // Check for duplicate linkIds
    const finalState = snapshots[snapshots.length - 1];
    const linkIds = finalState.visitedLinkIds;
    const uniqueLinkIds = new Set(linkIds);
    console.log(`Final visitedLinkIds: [${linkIds.join(', ')}]`);
    console.log(`Unique linkIds: ${uniqueLinkIds.size}`);

    const hasDuplicates = linkIds.length !== uniqueLinkIds.size;
    if (hasDuplicates) {
      console.log('ERROR: Duplicate linkIds detected!');
      const counts: Record<string, number> = {};
      linkIds.forEach(id => { counts[id] = (counts[id] || 0) + 1; });
      Object.entries(counts).forEach(([id, count]) => {
        if (count > 1) console.log(`  ${id}: ${count} times`);
      });
    }

    // Verify no duplicates
    expect(hasDuplicates).toBe(false);

    // The tour has three scenes and loops, so a full lap passes every one of
    // them; two is the floor that proves autopilot is walking rather than
    // sitting on the scene it started from.
    expect(uniqueIndices.size).toBeGreaterThanOrEqual(2);

    // Verify no rapid double-advancing (same index shouldn't appear, disappear, reappear)
    const indexSequence = snapshots.map(s => s.activeIndex);
    let prevIndex = -1;
    let changes = 0;
    for (const idx of indexSequence) {
      if (idx !== prevIndex) {
        changes++;
        prevIndex = idx;
      }
    }
    console.log(`Scene changes: ${changes}`);

    // The wait above already produced one change, so at least two means the
    // walk kept going after the first hop.
    expect(changes).toBeGreaterThanOrEqual(2);
  });

  test('should complete simulation after visiting all unique links', async ({ page }) => {
    test.setTimeout(180000);

    // Start simulation
    const simBtn = page.locator('#viewer-utility-bar button:has([class*="lucide-play"])');
    await simBtn.click();

    // Wait for simulation to complete (look for "Simulation Complete" toast).
    // The toast's role follows its importance: role=alert only for errors and
    // warnings, role=status for everything else (Notification component). This
    // one is dispatched with importance Success, so it is a status - the old
    // alert locator could never match it.
    const completeToast = page.locator('[role="status"]:has-text("Simulation Complete")');
    
    // Wait up to 2 minutes for completion
    await expect(completeToast).toBeVisible({ timeout: 120000 });

    // The completion toast is dispatched before the status settles, so reading
    // the state once right after it caught the simulation still "Running". Ask
    // for the state the test is actually about, with a bound: a simulation that
    // never stops must still fail here.
    const readState = () =>
      page.evaluate(() => {
        const state = (window as any).__RE_STATE__;
        return {
          activeIndex: state?.activeIndex ?? -1,
          visitedLinkIds: state?.simulation?.visitedLinkIds ?? [],
          simulationStatus: state?.simulation?.status ?? 'unknown',
        };
      });
    await expect
      .poll(async () => (await readState()).simulationStatus, { timeout: 10000 })
      .toBe('Idle');
    const finalState = await readState();

    console.log('=== Final Simulation State ===');
    console.log(`Active scene: ${finalState.activeIndex}`);
    console.log(`Visited linkIds: [${finalState.visitedLinkIds.join(', ')}]`);
    console.log(`Status: ${finalState.simulationStatus}`);

    // Verify simulation is stopped
    expect(finalState.simulationStatus).toBe('Idle');

    // Verify no duplicate linkIds
    const uniqueLinkIds = new Set(finalState.visitedLinkIds);
    expect(finalState.visitedLinkIds.length).toBe(uniqueLinkIds.size);
  });
});
