// Builds the tour archive the browser specs import for the single-scene edge case.
//
// The specs used to point at `artifacts/`, which is gitignored local output, so
// they could only pass on the machine that made those files. They now use the
// archives committed in this directory: `tour.vt.zip`, `tour_linked.vt.zip` and
// `tour_sim.vt.zip` are checked in, and `edge.zip` is built here from its source
// in `tour_edge/` with a fixed timestamp and compression, so it can be
// reproduced byte for byte.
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
const FIXED_DATE = new Date(0);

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
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
