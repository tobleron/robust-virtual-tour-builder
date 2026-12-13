/**
 * Temporary diagnostic: the browser suite cannot load a panorama on CI, and
 * every spec that needs the viewer then fails downstream. This prints what the
 * browser actually has, so the fix is aimed at a fact instead of a guess.
 * Delete once the viewer loads in CI.
 */
import { test } from '@playwright/test';
import path from 'path';
import { setupAIObservability, setupAuthentication } from './ai-helper';
import { loadProjectZipAndWait } from './e2e-helpers';

test('report viewer capabilities', async ({ page }) => {
  test.setTimeout(180000);

  const pageErrors: string[] = [];
  const apiCalls: string[] = [];
  page.on('pageerror', error => pageErrors.push(String(error).slice(0, 300)));
  const consoleLines: string[] = [];
  page.on('console', message => {
    const text = message.text();
    if (/pannellum|viewer|scene|load|error/i.test(text)) consoleLines.push(message.type() + ': ' + text.slice(0, 200));
  });
  page.on('response', response => {
    const url = response.url();
    if (url.includes('/api/') || url.includes('.zip')) {
      apiCalls.push(response.status() + ' ' + url.replace(/^https?:\/\/[^/]+/, '').slice(0, 160));
    }
  });

  await setupAuthentication(page, 'dev-token');
  await setupAIObservability(page);

  const gl = await page.evaluate(() => {
    const probe = (kind: 'webgl2' | 'webgl') => {
      try {
        const canvas = document.createElement('canvas');
        const context = canvas.getContext(kind) as WebGLRenderingContext | null;
        if (!context) return { kind, available: false };
        const info = context.getExtension('WEBGL_debug_renderer_info');
        return {
          kind,
          available: true,
          vendor: info ? String(context.getParameter(info.UNMASKED_VENDOR_WEBGL)) : null,
          renderer: info ? String(context.getParameter(info.UNMASKED_RENDERER_WEBGL)) : null,
        };
      } catch (error) {
        return { kind, available: false, error: String(error) };
      }
    };
    return [probe('webgl2'), probe('webgl')];
  });
  console.log('DIAG_WEBGL ' + JSON.stringify(gl));

  await page.addInitScript(() => {
    (window as any).__PANN_VEIWER_CALLS__ = [];
    let attempts = 0;
    const wrap = () => {
      const pannellum = (window as any).pannellum;
      if (pannellum && typeof pannellum.viewer === 'function' && !pannellum.__wrapped) {
        const original = pannellum.viewer;
        pannellum.viewer = function (...args: any[]) {
          (window as any).__PANN_VEIWER_CALLS__.push({ at: Date.now(), container: String(args[0]), keys: args[1] ? Object.keys(args[1]) : [] });
          const instance = original.apply(this, args);
          if (instance && typeof instance.destroy === 'function' && !instance.__wrappedDestroy) {
            const originalDestroy = instance.destroy.bind(instance);
            instance.destroy = function () {
              (window as any).__PANN_DESTROY__ = (window as any).__PANN_DESTROY__ ?? [];
              (window as any).__PANN_DESTROY__.push({ at: Date.now(), container: String(args[0]), stack: String(new Error().stack).slice(0, 1200) });
              return originalDestroy();
            };
            instance.__wrappedDestroy = true;
          }
          return instance;
        };
        pannellum.__wrapped = true;
        return true;
      }
      return false;
    };
    (window as any).__PANN_MUT__ = [];
    const attach = () => {
      const layer = document.getElementById('panorama-a');
      if (!layer) return false;
      const observer = new MutationObserver(records => {
        records.forEach(record => {
          (window as any).__PANN_MUT__.push({
            t: Date.now(),
            added: Array.from(record.addedNodes).map(node => node.nodeName + '.' + (node as Element).className).slice(0, 4),
            removed: Array.from(record.removedNodes).map(node => node.nodeName + '.' + (node as Element).className).slice(0, 4),
          });
        });
      });
      observer.observe(layer, { childList: true, subtree: true });
      (layer as any).__WATCHED__ = true;
      return true;
    };
    if (!attach()) {
      const timer = setInterval(() => {
        if (attach()) clearInterval(timer);
      }, 100);
    }

    if (!wrap()) {
      const timer = setInterval(() => {
        attempts += 1;
        if (wrap() || attempts > 200) clearInterval(timer);
      }, 50);
    }
  });

  await page.goto('/builder');
  await loadProjectZipAndWait(page, path.resolve(process.cwd(), 'tests/e2e/fixtures/tour_sim.vt.zip'), 90000);

  for (let i = 0; i < 12; i++) {
    const probe = await page.evaluate(() => {
      const state = (window as any).store?.getState?.() ?? {};
      const panoramas = Array.from(document.querySelectorAll('[id^="panorama-"]')).map(element => ({
        id: element.id,
        classes: element.className,
        children: Array.from(element.querySelectorAll('*')).slice(0, 6).map(child => child.tagName + '.' + child.className),
      }));
      const liveLayer = document.getElementById('panorama-a');
      return {
        sameNode: liveLayer ? (liveLayer as any).__WATCHED__ === true : null,
        pnlmContainers: document.querySelectorAll('.pnlm-render-container').length,
        canvasesNow: document.querySelectorAll('canvas').length,
        scenes: (state.inventory?.scenes ?? []).length,
        activeIndex: state.activeIndex ?? null,
        navigationFsm: state.navigationState?.navigationFsm ?? null,
        panoramas,
      };
    });
    console.log('DIAG_STATE t+' + i + 's ' + JSON.stringify(probe));
    await page.waitForTimeout(2000);
  }

  console.log('DIAG_PAGEERRORS ' + JSON.stringify(pageErrors.slice(0, 8)));
  const pannellumState = await page.evaluate(() => ({
    globalPresent: typeof (window as any).pannellum !== 'undefined',
    viewerCalls: ((window as any).__PANN_VEIWER_CALLS__ ?? []).slice(0, 6),
    viewerOnWindow: typeof (window as any).pannellumViewer !== 'undefined',
  }));
  console.log('DIAG_PANNELLUM ' + JSON.stringify(pannellumState));
  console.log('DIAG_CONSOLE ' + JSON.stringify(consoleLines.slice(0, 20)));
  const mutations = await page.evaluate(() => {
    const all = (window as any).__PANN_MUT__ ?? [];
    const removals = all.filter((entry: any) => entry.removed && entry.removed.length > 0);
    return { total: all.length, firstAdds: all.slice(0, 3), removals: removals.slice(0, 15) };
  });
  console.log('DIAG_MUTATIONS ' + JSON.stringify(mutations));
  const destroyCalls = await page.evaluate(() => ((window as any).__PANN_DESTROY__ ?? []).slice(0, 4));
  console.log('DIAG_DESTROY ' + JSON.stringify(destroyCalls));
  console.log('DIAG_APICALLS ' + JSON.stringify(apiCalls.slice(0, 40)));

  const environment = await page.evaluate(async () => {
    const frames: number[] = [];
    await new Promise<void>(resolve => {
      let count = 0;
      const tick = (time: number) => {
        frames.push(time);
        count += 1;
        if (count >= 20) resolve();
        else requestAnimationFrame(tick);
      };
      requestAnimationFrame(tick);
      setTimeout(resolve, 2000);
    });
    const layer = document.getElementById('panorama-a');
    const box = layer?.getBoundingClientRect();
    const state = (window as any).store?.getState?.() ?? {};
    return {
      visibilityState: document.visibilityState,
      hidden: document.hidden,
      framesInTwoSeconds: frames.length,
      layerSize: box ? { width: Math.round(box.width), height: Math.round(box.height) } : null,
      layerChildCount: layer ? layer.children.length : null,
      appMode: state.appMode ?? null,
      innerSize: { width: window.innerWidth, height: window.innerHeight },
    };
  });
  console.log('DIAG_ENVIRONMENT ' + JSON.stringify(environment));

  const summary = await page.evaluate(() => {
    const state = (window as any).store?.getState?.() ?? {};
    return {
      stateKeys: Object.keys(state).slice(0, 40),
      inventoryShape: state.inventory ? Object.keys(state.inventory).slice(0, 10) : null,
      sceneOrderLength: Array.isArray(state.sceneOrder) ? state.sceneOrder.length : null,
      sceneItems: document.querySelectorAll('.scene-item').length,
      activeIndex: state.activeIndex ?? null,
      sceneOrderLength: Array.isArray(state.sceneOrder) ? state.sceneOrder.length : null,
      structuralRevision: state.structuralRevision ?? null,
      sessionId: state.sessionId ?? null,
      appModeTag: state.appMode?.TAG ?? null,
      canvases: document.querySelectorAll('canvas').length,
      images: Array.from(document.images).map(image => ({ src: image.src.slice(0, 60), complete: image.complete, width: image.naturalWidth })),
    };
  });
  console.log('DIAG_SUMMARY ' + JSON.stringify(summary));

  await page.screenshot({ path: 'test-results/diag-viewer.png' });
});
