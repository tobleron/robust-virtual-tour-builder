import { test, expect } from '@playwright/test';
import { resetClientState, setupAuthentication } from './e2e-helpers';

/**
 * A control that refuses input has to ship with its way out.
 *
 * While a project is opening the name field does not take typing, and the badge
 * says the tour is opening. If the tour never opens, both of those must stop:
 * the field has to be usable again, the badge must not go on saying it is
 * opening, and it must not fall back to "All changes saved" over a builder that
 * has nothing in it and cannot save. The notice above the sidebar carries the
 * way out, and this checks that it is there and that it works.
 */
test('a tour that does not open leaves the field usable and the badge honest', async ({ page }) => {
  test.setTimeout(180000);
  await setupAuthentication(page, 'dev-token');
  await resetClientState(page, { authToken: 'dev-token' });
  // The tour is expected and never arrives.
  await page.route('**/api/project/dashboard/projects/**', route => route.abort());

  await page.goto('/builder?projectId=tour-that-never-opens', { waitUntil: 'domcontentloaded' });

  const notice = page.getByTestId('boot-restore-notice');
  await expect(notice).toBeVisible({ timeout: 60000 });

  const badge = page.getByTestId('save-status');
  const badgeText = ((await badge.textContent()) ?? '').trim();
  expect(badgeText).not.toBe('All changes saved');
  expect(badgeText).not.toContain('Opening your tour');

  const nameInput = page.locator('#project-name-input');
  await expect(nameInput).toBeEnabled({ timeout: 15000 });

  // The way out: start a new tour, and the badge stops saying saving is off.
  await page.getByTestId('boot-restore-start-new').click();
  await expect(notice).toHaveCount(0, { timeout: 15000 });
  await expect(badge).not.toContainText('Saving is off', { timeout: 15000 });
  await expect(nameInput).toBeEnabled();
});
