// Builds the tour archive the browser specs import for the single-scene edge case.
//
// The specs used to point at `artifacts/`, which is gitignored local output, so
// they could only pass on the machine that made those files. They now use the
// archives committed in this directory: `tour.vt.zip`, `tour_linked.vt.zip` and
// `tour_sim.vt.zip` are checked in, and `edge.zip` is built here from its source
// in `tour_edge/` with a fixed timestamp and compression, so it can be
// reproduced byte for byte.
//
// `layan_complete_tour.zip` is built here too. The ingestion spec imports a
// large tour: the original was a 29-scene client project named Layan, and the
// spec still asserts 29 scenes and a name matching /Layan/i. Only a single-scene
// archive survived in this directory, so the spec could not pass. The project
// below is built to the same shape, 29 scenes in one chain, so the assertion
// keeps testing what it was written to test.
//
//   node tests/e2e/fixtures/setup_fixtures.mjs
//
// This script used to regenerate the fixture images from `public/images/logo.png`
// as well. That file no longer exists, so it could not run at all; the images are
// committed and are not rebuilt here.

import fs from 'fs';
import path from 'path';
import { fileURLToPath } from 'url';
import JSZip from 'jszip';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const COMMITTED_ZIPS = ['tour.vt.zip', 'tour_linked.vt.zip', 'tour_sim.vt.zip'];
const EDGE_SOURCE = path.join(__dirname, 'tour_edge');
const LAYAN_SCENE_COUNT = 29;
const FIXED_DATE = new Date(0);

function sceneLabel(n) {
  return `Layan ${String(n).padStart(2, '0')}`;
}

// 29 scenes in a single chain, all sharing one image, which is what the importer
// reads: it takes the scene list from project.json and does not dedupe by file.
function layanProject() {
  const scenes = [];
  for (let n = 1; n <= LAYAN_SCENE_COUNT; n += 1) {
    const next = n === LAYAN_SCENE_COUNT ? 1 : n + 1;
    scenes.push({
      id: `scene-${n}`,
      name: sceneLabel(n),
      label: sceneLabel(n),
      file: 'images/image.jpg',
      hotspots: [
        {
          linkId: `link-${n}`,
          yaw: 0.0,
          pitch: 0.0,
          targetSceneId: `scene-${next}`,
          target: sceneLabel(next),
          targetYaw: 0.0,
          targetPitch: 0.0,
          viewFrame: { yaw: 0.0, pitch: 0.0 },
        },
      ],
      quality: { score: 9, stats: { avgLuminance: 120 } },
      colorGroup: '1',
    });
  }
  return { id: 'layan-complete-tour', tourName: 'Layan Complete Tour', scenes };
}

async function main() {
  for (const name of COMMITTED_ZIPS) {
    const zipPath = path.join(__dirname, name);
    if (!fs.existsSync(zipPath)) {
      throw new Error(`Missing committed E2E project archive: ${zipPath}`);
    }
    console.log(`Verified ${name}`);
  }

  const edgeZip = new JSZip();
  edgeZip.file('project.json', fs.readFileSync(path.join(EDGE_SOURCE, 'project.json')), { date: FIXED_DATE });
  edgeZip.file('images/image.jpg', fs.readFileSync(path.join(EDGE_SOURCE, 'images', 'image.jpg')), { date: FIXED_DATE });
  const buffer = await edgeZip.generateAsync({
    type: 'nodebuffer',
    compression: 'DEFLATE',
    compressionOptions: { level: 9 },
  });
  fs.writeFileSync(path.join(__dirname, 'edge.zip'), buffer);
  console.log(`Created edge.zip (${buffer.length} bytes)`);

  const layanZip = new JSZip();
  // createFolders: false keeps the implicit `images/` entry out, so every entry
  // carries FIXED_DATE and the archive comes out byte for byte the same each run.
  layanZip.file('project.json', JSON.stringify(layanProject(), null, 2), { date: FIXED_DATE, createFolders: false });
  layanZip.file('images/image.jpg', fs.readFileSync(path.join(__dirname, 'image.jpg')), {
    date: FIXED_DATE,
    createFolders: false,
  });
  const layanBuffer = await layanZip.generateAsync({
    type: 'nodebuffer',
    compression: 'DEFLATE',
    compressionOptions: { level: 9 },
  });
  fs.writeFileSync(path.join(__dirname, 'layan_complete_tour.zip'), layanBuffer);
  console.log(`Created layan_complete_tour.zip (${layanBuffer.length} bytes, ${LAYAN_SCENE_COUNT} scenes)`);
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
