/**
 * Does this runner's browser have a working renderer?
 *
 * Shard 7 failed teaser-advanced:87 on three heads with `this device's maximum
 * supported size is 0px`, and shard 5 logged `Your browser does not have the
 * necessary WebGL support` eight minutes before a navigation assertion failed.
 * A green shard on a runner with no WebGL means much less than a green shard on
 * a live one, and nothing in the CI output told them apart: the only place the
 * probe ran was inside a test that skipped.
 *
 * So this runs once per browser job, before and after the suite, and prints one
 * line. It always exits 0: it reports, it does not gate.
 */
import { chromium } from 'playwright';

const probe = async () => {
  const browser = await chromium.launch({ headless: true });
  try {
    const page = await browser.newPage();
    return await page.evaluate(() => {
      const read = () => {
        const canvas = document.createElement('canvas');
        const gl = canvas.getContext('webgl2') ?? canvas.getContext('webgl');
        if (!gl) return { webgl: false, maxTextureSize: 0, maxRenderbufferSize: 0, drewAPixel: false };
        const maxTextureSize = gl.getParameter(gl.MAX_TEXTURE_SIZE);
        const maxRenderbufferSize = gl.getParameter(gl.MAX_RENDERBUFFER_SIZE);
        const target = document.createElement('canvas');
        target.width = 4;
        target.height = 4;
        const drawGl = target.getContext('webgl2') ?? target.getContext('webgl');
        let drewAPixel = false;
        if (drawGl) {
          drawGl.clearColor(1, 0, 0, 1);
          drawGl.clear(drawGl.COLOR_BUFFER_BIT);
          const pixel = new Uint8Array(4);
          drawGl.readPixels(0, 0, 1, 1, drawGl.RGBA, drawGl.UNSIGNED_BYTE, pixel);
          drewAPixel = pixel[0] > 0;
          drawGl.getExtension('WEBGL_lose_context')?.loseContext();
        }
        gl.getExtension('WEBGL_lose_context')?.loseContext();
        return { webgl: true, maxTextureSize, maxRenderbufferSize, drewAPixel };
      };
      return read();
    });
  } finally {
    await browser.close();
  }
};

const label = process.argv[2] ?? 'probe';
try {
  const result = await probe();
  const renderable = result.webgl && result.maxTextureSize >= 4096 && result.drewAPixel;
  console.log(`RENDER_PROBE ${label} ${JSON.stringify({ ...result, renderable })}`);
} catch (error) {
  console.log(`RENDER_PROBE ${label} {"error":${JSON.stringify(String(error))}}`);
}
process.exit(0);
