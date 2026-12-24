import { test, expect, Page } from '@playwright/test';
import fs from 'fs';
import os from 'os';
import path from 'path';
import JSZip from 'jszip';
import { setupAIObservability, setupAuthentication } from './ai-helper';
import { loadProjectZipAndWait } from './e2e-helpers';

/**
 * A tour package whose scenes are not all linked to each other is still the
 * user's tour. Import used to delete every scene that no hotspot pointed at,
 * and said nothing: a 50-room package arrived as a shorter tour that looked
 * complete, and the missing rooms were gone on the next reload too.
 *
 * The package here has 50 scenes and no hotspots at all, which is the shape a
 * tour exported from another tool, or a tour whose links have not been drawn
 * yet, arrives in.
 */
async function writeUnlinkedPackage(sceneCount: number): Promise<string> {
  const image = fs.readFileSync(path.resolve(process.cwd(), 'tests/e2e/fixtures/image.jpg'));
  const zip = new JSZip();
  const scenes = Array.from({ length: sceneCount }, (_, i) => ({
    id: `scene-${i + 1}`,
    name: `Scene ${i + 1}`,
    label: `Scene ${i + 1}`,
    file: `images/image-${i + 1}.jpg`,
    hotspots: [],
    quality: { score: 8, stats: { avgLuminance: 120 } },
    category: 'indoor',
    floor: '0',
    colorGroup: '1',
  }));
  zip.file('project.json', JSON.stringify({ id: 'scale-unlinked', tourName: 'Scale Unlinked', scenes }));
  for (let i = 1; i <= sceneCount; i += 1) {
    zip.file(`images/image-${i}.jpg`, image);
  }
  const buffer = await zip.generateAsync({ type: 'nodebuffer' });
  const out = path.join(os.tmpdir(), `scale-unlinked-${sceneCount}.vt.zip`);
  fs.writeFileSync(out, buffer);
  return out;
}

const sceneCountInState = (page: Page) =>
  page.evaluate(() => ((window as any).__RE_STATE__?.sceneOrder?.length ?? -1) as number);

test.describe('Import keeps scenes nobody has linked yet', () => {
  test('a 50-scene package with no hotspots imports 50 scenes', async ({ page }) => {
    test.setTimeout(180000);
    await setupAIObservability(page);
    await setupAuthentication(page, 'dev-token');
    await page.goto('/builder');

    const zipPath = await writeUnlinkedPackage(50);
    await loadProjectZipAndWait(page, zipPath, 120000);

    await expect
      .poll(async () => sceneCountInState(page), { timeout: 60000 })
      .toBe(50);
  });
});
