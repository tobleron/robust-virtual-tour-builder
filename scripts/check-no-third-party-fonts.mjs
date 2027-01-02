#!/usr/bin/env node
/* The production build is where a font CDN reference would come back from: a
   template string in a ReScript module, an @import in a stylesheet, or a link
   added to index.html. The browser job greps an exported package and the unit
   suite greps the sources; this is the built dist, which CI builds after the
   tests run. */
import fs from 'fs';
import path from 'path';

const HOSTS = ['fonts.googleapis.com', 'fonts.gstatic.com'];
const TEXT = /\.(html?|css|js|mjs|json|txt|xml|svg)$/i;
const dist = path.join(process.cwd(), 'dist');

if (!fs.existsSync(dist)) {
  console.error(`No dist/ at ${dist}. Run npm run build first.`);
  process.exit(1);
}

const offenders = [];
const walk = (dir) => {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      walk(full);
    } else if (TEXT.test(entry.name)) {
      const text = fs.readFileSync(full, 'utf8');
      const hit = HOSTS.find((host) => text.includes(host));
      if (hit) offenders.push(`${path.relative(dist, full)} names ${hit}`);
    }
  }
};
walk(dist);

if (offenders.length > 0) {
  console.error('The built app still reaches a third-party font host:');
  for (const line of offenders) console.error(`  ${line}`);
  process.exit(1);
}

const fontFiles = [];
const collectFonts = (dir) => {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) collectFonts(full);
    else if (entry.name.endsWith('.woff2')) fontFiles.push(path.relative(dist, full));
  }
};
collectFonts(dist);
if (fontFiles.length < 2) {
  console.error(`Expected the built app to ship its font files, found: ${fontFiles.join(', ') || 'none'}`);
  process.exit(1);
}

console.log(`No third-party font host in dist/. Shipped: ${fontFiles.join(', ')}`);
