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
            // Count the whole built frontend, not just the modules a test
            // happens to import. Without this the totals are taken over the
            // files the suite touches, so a new module with no tests is not in
            // the denominator and cannot lower the floor: the number measures
            // how well the tested code is tested, not how much of the app is.
            include: ['src/**/*.bs.js'],
            // Floors, not targets, and both measured rather than chosen.
            //
            // Measured on 2026-12-24 at e60e63bc, the first run with the
            // `include` above, over the whole built frontend: lines 56.09%
            // (10985/19584), branches 43.56% (3975/9125), statements 55.41%,
            // functions 53.56%. The floors sit one to two points under lines and
            // branches, about the run-to-run jitter, so ordinary work does not
            // trip them while a real drop, including one untested module of any
            // size, fails the run. Raise them when the numbers rise; never lower
            // them to make a change pass.
            thresholds: {
                lines: 55,
                branches: 42
            }
        }
    },
});
