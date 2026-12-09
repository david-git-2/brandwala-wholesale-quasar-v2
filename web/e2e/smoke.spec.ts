import { expect, test } from '@playwright/test';

test('loads TradeFlow BD app shell', async ({ page }) => {
  await page.goto('/');

  await expect(page).toHaveTitle(/TradeFlow BD/i);
  await expect(page.locator('#q-app')).toBeAttached();
});
