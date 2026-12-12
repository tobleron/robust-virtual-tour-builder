import { Page } from '@playwright/test';

/**
 * AI-Helper: Enhances Playwright logs with application-specific context
 * to help AI agents diagnose and fix code.
 */
type ObservabilityOptions = {
  verboseConsole?: boolean;
};

export async function setupAIObservability(page: Page, options: ObservabilityOptions = {}) {
  const verboseConsole = options.verboseConsole ?? process.env.E2E_VERBOSE_CONSOLE === '1';

  // 1. Capture Unhandled Exceptions that might not trigger a crash but indicate bugs
  page.on('pageerror', (exception) => {
    console.error('[BROWSER][pageerror]', exception?.message ?? 'unknown');
  });

  page.on('requestfailed', (request) => {
    const failure = request.failure();
    const text = failure?.errorText ?? 'unknown';
    console.warn(`[BROWSER][requestfailed] ${request.method()} ${request.url()} ${text}`);
  });

  page.on('response', (response) => {
    if (response.status() >= 400) {
      console.warn(
        `[BROWSER][response] ${response.status()} ${response.url()} (${response.statusText()})`,
      );
    }
  });

  // 3. Forward Browser Logs to Terminal (errors/warnings by default).
  page.on('console', msg => {
    if (verboseConsole || msg.type() === 'error' || msg.type() === 'warning') {
      const textParts = [msg.text(), ...msg.args().map(arg => arg.type === 'string' ? arg.value : arg.type)];
      console.log(`[BROWSER][${msg.type()}] ${textParts.join(' ')}`);
    }
  });

  // 3. Inject a state-dumping utility and log capture
  await page.addInitScript(() => {
    // Capture logs for testing verification
    (window as any).__debugLogs = [];
    const originalConsoleLog = console.log;
    const originalConsoleWarn = console.warn;
    const originalConsoleError = console.error;

    console.log = (...args: any[]) => {
      (window as any).__debugLogs.push(args.map(a => String(a)).join(' '));
      originalConsoleLog.apply(console, args);
    };

    const originalConsoleInfo = console.info;
    console.info = (...args: any[]) => {
      (window as any).__debugLogs.push(args.map(a => String(a)).join(' '));
      originalConsoleInfo.apply(console, args);
    };

    console.warn = (...args: any[]) => {
      (window as any).__debugLogs.push(args.map(a => String(a)).join(' '));
      originalConsoleWarn.apply(console, args);
    };

    console.error = (...args: any[]) => {
      // Avoid infinite loops if error logging causes errors
      try {
        (window as any).__debugLogs.push(args.map(a => String(a)).join(' '));
      } catch (e) { }
      originalConsoleError.apply(console, args);
    };

    window.addEventListener('error', (event) => {
      // Use original console error to avoid double capturing if possible, or just accept it.
      // Using console.error here will trigger the overridden console.error above.
      console.error('[AI-STATE-DUMP]', {
        message: event.message,
        filename: event.filename,
        lineno: event.lineno,
        colno: event.colno,
        state: (window as any).__RE_STATE__ // If we expose it in App.res
      });
    });

  });
}

// A dozen specs import `setupAuthentication` from this module, but it lives in
// `e2e-helpers`. Re-exporting it here keeps those imports working and avoids an
// import cycle, since `e2e-helpers` does not import this file.
export { setupAuthentication } from './e2e-helpers';
