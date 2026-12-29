import { defineConfig } from '@rsbuild/core';
import { pluginReact } from '@rsbuild/plugin-react';

export const BUNDLE_BUDGETS = {
  maxTotalJsBytes: 4_500_000,
  maxTotalGzipBytes: 750_000,
  maxLargestChunkBytes: 2_000_000,
};

const devAutoReloadEnabled = process.env.RSBUILD_AUTO_RELOAD !== '0';
/* The end-to-end suite sets RSBUILD_E2E. Lazy compilation serves dynamically
   imported chunks through a dev-server proxy, and under CI load that request
   aborts: the exporter chunk never arrives, pressing Publish does nothing, and
   the suite tests the bundler instead of the app. Off for the tests, on for
   people developing. */
const e2eMode = process.env.RSBUILD_E2E === '1';
const buildCommand = process.argv.includes('build') ? 'build' : 'dev';
const isProductionBuild = buildCommand === 'build';
const appMode = isProductionBuild ? 'production' : 'development';

export default defineConfig({
  plugins: [pluginReact()],
  source: {
    entry: {
      index: './src/index.js',
    },
    define: {
      __APP_MODE__: JSON.stringify(appMode),
      __APP_DEV__: JSON.stringify(!isProductionBuild),
      __APP_PROD__: JSON.stringify(isProductionBuild),
    },
    include: [
      /[\\/]node_modules[\\/]@rescript[\\/]react[\\/]/,
      /[\\/]node_modules[\\/]rescript-vitest[\\/]/,
    ],
  },
  resolve: {
    alias: {
      '@': './src',
    },
  },
  html: {
    template: './index.html',
    templateParameters: {
      title: process.env.APP_TITLE || 'Robust Virtual Tour Builder',
      description: process.env.APP_DESCRIPTION || 'Professional-grade virtual tour builder for real estate. Create immersive 360° panoramic tours with hotspot navigation, automated path generation, and high-quality exports.',
      publicUrl: process.env.PUBLIC_URL || '',
      author: 'App',
      siteName: 'Robust Virtual Tour Builder',
    },
  },
  output: {
    // Output to dist/ directory for production builds
    distPath: {
      root: 'dist',
      js: 'static/js',
      css: 'static/css',
      svg: 'static/svg',
      font: 'static/font',
      image: 'static/images',
      media: 'static/media',
    },
    // Enable content-based hashing for cache busting
    filenameHash: true,
    // Clean dist folder before each build
    cleanDistPath: true,
    // Generate asset manifest for service worker
    manifest: 'asset-manifest.json',
    // Inject styles into <style> tags in development (avoid HMR loops)
    injectStyles: true,
    // Source maps for production debugging
    sourceMap: {
      js: 'source-map',
      css: true,
    },
  },
  performance: {
    // Chunk splitting for better caching
    chunkSplit: {
      strategy: 'split-by-module',
    },
    // Remove console logs in production
    removeConsole: true,
  },
  experiments: {
    lazyCompilation: !e2eMode,
  },
  dev: {
    hmr: devAutoReloadEnabled,
    liveReload: devAutoReloadEnabled,
    client: {
      reconnect: devAutoReloadEnabled ? 20 : 0,
      overlay: devAutoReloadEnabled ? { runtime: false } : false,
      logLevel: devAutoReloadEnabled ? 'info' : 'silent',
    },
  },
  server: {
    proxy: {
      '/api': {
        target: 'http://127.0.0.1:8080',
        changeOrigin: true,
        secure: false,
      },
      '/session': {
        target: 'http://127.0.0.1:8080',
        changeOrigin: true,
        secure: false,
      },
      '/health': {
        target: 'http://127.0.0.1:8080',
        changeOrigin: true,
        secure: false,
      },
    },
  },
});
