import type { CustomerOrderListItem } from '../types';

export const CUSTOMER_ORDERS_PAGE_SIZE = 20;

export function getNextCustomerOrdersOffset(
  lastPage: CustomerOrderListItem[],
  allPages: CustomerOrderListItem[][],
): number | undefined {
  if (lastPage.length < CUSTOMER_ORDERS_PAGE_SIZE) {
    return undefined;
  }
  return allPages.reduce((sum, page) => sum + page.length, 0);
}

export async function fetchAllCustomerShopOrdersPages(
  fetchPage: (offset: number) => Promise<CustomerOrderListItem[]>,
): Promise<CustomerOrderListItem[]> {
  const merged: CustomerOrderListItem[] = [];
  let offset = 0;
  for (;;) {
    const page = await fetchPage(offset);
    merged.push(...page);
    if (page.length < CUSTOMER_ORDERS_PAGE_SIZE) {
      break;
    }
    offset += page.length;
  }
  return merged;
}