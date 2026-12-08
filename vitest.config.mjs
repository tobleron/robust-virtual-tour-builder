import { defineConfig } from 'vitest/config';

export default defineConfig({
    test: {
        include: [
            'tests/**/*.test.bs.js',
            'tests/**/*.test.js',
            'tests/unit/AppContextTest.bs.js',
            'tests/unit/UiReducerTest.bs.js'
        ],
        environment: 'jsdom',
        globals: true,
        setupFiles: [
            'tests/vitest-setup.js',
            'tests/unit/LabelMenu_v.test.setup.jsx',
            'tests/unit/UploadProcessor_v.test.setup.js',
            'tests/unit/HotspotLine_v.test.setup.js',
            'tests/unit/Components_v.test.setup.jsx'
        ],
        server: {
            deps: {
                inline: ['sonner']
            }
        },
        coverage: {
            provider: 'v8',
            reporter: ['text-summary', 'lcov'],
            // Floors, not targets. Both sit a little under what the suite
            // measured on 2026-12-06 (54.72% lines, 41.18% branches) so ordinary
            // work does not trip them, while a real drop fails the run.
            thresholds: {
                lines: 54,
                branches: 41
            }
        }
    },
});
