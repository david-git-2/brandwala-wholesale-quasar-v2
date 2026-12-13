import { ref } from 'vue';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  routerPushMock,
  routerReplaceMock,
  invalidateQueriesMock,
  requestConfirmationMock,
  submitOrderMock,
  updateQtyMutateAsyncMock,
  updatePriceMutateAsyncMock,
  removeItemMutateAsyncMock,
  unsavedLeaveGuardArgs,
} = vi.hoisted(() => ({
  routerPushMock: vi.fn(),
  routerReplaceMock: vi.fn(),
  invalidateQueriesMock: vi.fn(),
  requestConfirmationMock: vi.fn(),
  submitOrderMock: vi.fn(),
  updateQtyMutateAsyncMock: vi.fn(),
  updatePriceMutateAsyncMock: vi.fn(),
  removeItemMutateAsyncMock: vi.fn(),
  unsavedLeaveGuardArgs: [] as any[],
}));

vi.mock('vue-router', () => ({
  useRoute: () => ({ params: { tenantSlug: 'acme' }, query: { shopId: '10' } }),
  useRouter: () => ({ push: routerPushMock, replace: routerReplaceMock }),
}));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: (k: string) => k }),
}));

vi.mock('@tanstack/vue-query', () => ({
  useQueryClient: () => ({ invalidateQueries: invalidateQueriesMock }),
}));

vi.mock('src/utils/appFeedback', () => ({
  requestConfirmation: requestConfirmationMock,
  showErrorNotification: vi.fn(),
}));

vi.mock('src/composables/useUnsavedLeaveGuard', () => ({
  useUnsavedLeaveGuard: (opts: any) => {
    unsavedLeaveGuardArgs.push(opts);
  },
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => ({ tenantId: 1 }),
}));

vi.mock('../stores/shopOrderStore', () => ({
  useShopOrderStore: () => ({ submitOrder: submitOrderMock }),
}));

vi.mock('../services/courierChargeEstimate', () => ({
  fetchCourierChargeEstimate: vi.fn().mockResolvedValue({
    deliveryMin: 60,
    deliveryMax: 130,
    codPercentMin: 1,
    codPercentMax: 1,
    codFlatMin: null,
    codFlatMax: null,
  }),
}));

vi.mock('../composables/useShopCartSelection', () => ({
  useShopCartSelection: () => ({
    selectedShopId: ref(10),
    scopedActiveCarts: ref([]),
    showShopCartTabs: ref(false),
    showCartPicker: ref(false),
    currentShopCartInfo: ref({
      shop_id: 10,
      shop_name: 'Test Shop',
      currency_symbol: '৳',
    }),
    selectShopCart: vi.fn(),
    formatActiveCartTotal: vi.fn(),
    goBack: vi.fn(),
  }),
}));

vi.mock('../composables/useShopCartMutations', () => ({
  useShopCartMutations: () => ({
    updateQtyMutation: {
      isPending: ref(false),
      mutateAsync: updateQtyMutateAsyncMock,
    },
    removeItemMutation: {
      isPending: ref(false),
      mutateAsync: removeItemMutateAsyncMock,
    },
    updatePriceMutation: {
      isPending: ref(false),
      mutateAsync: updatePriceMutateAsyncMock,
    },
  }),
}));

import { useShopCartPageLogic } from '../composables/useShopCartPageLogic';
import type { ActiveCartItem, ShopCartItem } from '../repositories/shopCartRepository';

const makeItem = (overrides: Partial<ShopCartItem> = {}): ShopCartItem =>
  ({
    id: 101,
    product_id: 55,
    name: 'Test Shirt',
    quantity: 6,
    minimum_order_quantity: 4,
    unit_price: { amount: 200, currency_id: 1, code: 'BDT', symbol: '৳' },
    sell_price: { amount: 350, currency_id: 1, code: 'BDT', symbol: '৳' },
    resell_minimum_price: { amount: 500, currency_id: 1, code: 'BDT', symbol: '৳' },
    ...overrides,
  }) as ShopCartItem;

const setupLogic = (opts: {
  shopType?: 'vendor_catalog' | 'fixed_price' | 'dropship';
  items?: ShopCartItem[];
  itemCount?: number;
  printCharge?: number;
  packingCharge?: number;
  permissions?: { is_over_credit_limit?: boolean; can_place_order?: boolean };
}) => {
  const items = ref<ShopCartItem[]>(opts.items ?? [makeItem()]);
  const itemCount = ref(opts.itemCount ?? items.value.reduce((s, i) => s + i.quantity, 0));
  const cart = ref({
    id: 99,
    shop_id: 10,
    shop_type: opts.shopType ?? 'vendor_catalog',
    default_print_charge_amount: opts.printCharge ?? 20,
    default_packing_charge_amount: opts.packingCharge ?? 10,
  });
  const activeCarts = ref<ActiveCartItem[]>([]);
  const isCartsLoading = ref(false);
  const cartTotal = ref(1000);
  const buyerCartTotal = ref(600);
  const permissions = ref(opts.permissions ?? null);

  return useShopCartPageLogic(
    activeCarts,
    isCartsLoading,
    cart,
    items,
    itemCount,
    cartTotal,
    buyerCartTotal,
    permissions,
  );
};

describe('useShopCartPageLogic (ShopCartPage.vue)', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    unsavedLeaveGuardArgs.length = 0;
    Object.defineProperty(globalThis, 'localStorage', {
      value: {
        getItem: vi.fn(() => null),
        setItem: vi.fn(),
        removeItem: vi.fn(),
        clear: vi.fn(),
      },
      configurable: true,
    });
  });

  it('TC-QTY-06: blocks direct vendor_catalog submission when existing item quantity is below MOQ', async () => {
    requestConfirmationMock.mockResolvedValue(true);
    submitOrderMock.mockResolvedValue({ success: true, data: { order_id: 1 } });

    const logic = setupLogic({
      shopType: 'vendor_catalog',
      items: [makeItem({ quantity: 3, minimum_order_quantity: 6 })],
      itemCount: 3,
    });

    await logic.handleButtonClick();

    expect(submitOrderMock).not.toHaveBeenCalled();
  });

  it('TC-QTY-07: aborts order placement when saveAllCartEdits fails and registers leave guard', async () => {
    updateQtyMutateAsyncMock.mockRejectedValue(new Error('insufficient stock: requested 5, available 3'));

    const logic = setupLogic({
      shopType: 'fixed_price',
      items: [makeItem({ id: 101, quantity: 3, available_units: 10 })],
      itemCount: 3,
    });

    logic.adjustItemQtyLocal({ id: 101, quantity: 3 }, 2);
    expect(logic.hasUnsavedEdits.value).toBe(true);

    await expect(logic.handleButtonClick()).rejects.toThrow('insufficient stock');
    expect(logic.hasUnsavedEdits.value).toBe(true);
    expect(requestConfirmationMock).not.toHaveBeenCalled();
    expect(submitOrderMock).not.toHaveBeenCalled();
    expect(unsavedLeaveGuardArgs.length).toBeGreaterThan(0);
    expect(unsavedLeaveGuardArgs[0].isDirty.value).toBe(true);
  });

  it('TC-PLR-01: disables checkout when can_place_order is false', async () => {
    const logic = setupLogic({
      shopType: 'fixed_price',
      itemCount: 2,
      permissions: { can_place_order: false },
    });

    expect(logic.checkoutDisabled.value).toBe(true);
    expect(logic.checkoutDisabledReason.value).toBe('shop.cart_place_order_not_allowed');

    await logic.handleButtonClick();
    expect(submitOrderMock).not.toHaveBeenCalled();
  });

  it('TC-CRD-01: disables checkout when group is over shop credit limit', async () => {
    const logic = setupLogic({
      shopType: 'fixed_price',
      itemCount: 2,
      permissions: { is_over_credit_limit: true },
    });

    expect(logic.checkoutDisabled.value).toBe(true);
    expect(logic.checkoutDisabledReason.value).toBe('shop.cart_over_credit_limit');

    await logic.handleButtonClick();
    expect(submitOrderMock).not.toHaveBeenCalled();
  });

  it('TC-PRC-01: blocks save and disables checkout on dropship price floor violation', async () => {
    const logic = setupLogic({
      shopType: 'dropship',
      items: [makeItem({ id: 101, quantity: 2, resell_minimum_price: { amount: 500, currency_id: 1, code: 'BDT', symbol: '৳' } })],
      itemCount: 2,
    });

    logic.updatePriceLocal({ id: 101, sell_price: { amount: 600 } }, 450);

    expect(logic.hasFloorViolation.value).toBe(true);
    expect(logic.checkoutDisabled.value).toBe(true);
    expect(logic.checkoutDisabledReason.value).toBe('shop.cart_price_below_floor');

    await logic.saveAllCartEdits();
    expect(updatePriceMutateAsyncMock).not.toHaveBeenCalled();
  });

  it('TC-PRC-06: skips price floor check when unit_minimum_sell_price_amount is 0 or null', async () => {
    updatePriceMutateAsyncMock.mockResolvedValue({});
    const logic = setupLogic({
      shopType: 'dropship',
      items: [
        makeItem({
          id: 101,
          quantity: 2,
          resell_minimum_price: { amount: 0, currency_id: 1, code: 'BDT', symbol: '৳' },
        }),
      ],
      itemCount: 2,
    });

    logic.updatePriceLocal({ id: 101, sell_price: { amount: 600 } }, 1);
    expect(logic.hasFloorViolation.value).toBe(false);

    await logic.saveAllCartEdits();
    expect(updatePriceMutateAsyncMock).toHaveBeenCalledWith({
      cartItemId: 101,
      price: 1,
      shopId: 10,
    });
  });

  it('TC-PRC-04 & TC-PRC-08: omits dropship charges for non-dropship and scales packingCharge by itemCount for dropship', () => {
    const nonDropship = setupLogic({
      shopType: 'fixed_price',
      printCharge: 20,
      packingCharge: 10,
      itemCount: 5,
    });
    expect(nonDropship.printCharge.value).toBe(0);
    expect(nonDropship.packingCharge.value).toBe(0);

    const dropship = setupLogic({
      shopType: 'dropship',
      printCharge: 20,
      packingCharge: 10,
      itemCount: 5,
    });
    expect(dropship.printCharge.value).toBe(20);
    expect(dropship.packingCharge.value).toBe(50);
  });

  it('TC-IDM-01: prevents duplicate submitOrder calls while placingOrder is in flight', async () => {
    requestConfirmationMock.mockResolvedValue(true);
    let resolveSubmit!: (v: any) => void;
    submitOrderMock.mockImplementation(
      () =>
        new Promise((resolve) => {
          resolveSubmit = resolve;
        }),
    );

    const logic = setupLogic({
      shopType: 'fixed_price',
      items: [makeItem({ quantity: 2 })],
      itemCount: 2,
    });

    const first = logic.handleButtonClick();
    // Allow confirmation promise to resolve and submitOrder to start
    await Promise.resolve();
    await Promise.resolve();
    expect(logic.placingOrder.value).toBe(true);

    const second = logic.handleButtonClick();
    resolveSubmit({ success: true, data: { order_id: 500 } });
    await Promise.all([first, second]);

    expect(submitOrderMock).toHaveBeenCalledTimes(1);
  });

  it('TC-CNV-01: saves unsaved edits, confirms, submits order, invalidates queries, and routes for fixed_price/vendor_catalog', async () => {
    updateQtyMutateAsyncMock.mockResolvedValue({});
    requestConfirmationMock.mockResolvedValue(true);
    submitOrderMock.mockResolvedValue({ success: true, data: { order_id: 77 } });

    const logic = setupLogic({
      shopType: 'fixed_price',
      items: [makeItem({ id: 101, quantity: 2 })],
      itemCount: 2,
    });

    logic.adjustItemQtyLocal({ id: 101, quantity: 2 }, 1);
    await logic.handleButtonClick();

    expect(updateQtyMutateAsyncMock).toHaveBeenCalledWith({
      cartItemId: 101,
      quantity: 3,
      shopId: 10,
    });
    expect(requestConfirmationMock).toHaveBeenCalledTimes(1);
    expect(submitOrderMock).toHaveBeenCalledWith(99, '', '', '', null);
    expect(invalidateQueriesMock).toHaveBeenCalledTimes(2);
    expect(routerPushMock).toHaveBeenCalledTimes(1);
  });

  it('TC-CNV-06: dropship cart auto-saves edits and routes to dropship wizard without confirmation dialog', async () => {
    updateQtyMutateAsyncMock.mockResolvedValue({});

    const logic = setupLogic({
      shopType: 'dropship',
      items: [
        makeItem({
          id: 101,
          quantity: 2,
          sell_price: { amount: 600, currency_id: 1, code: 'BDT', symbol: '৳' },
        }),
      ],
      itemCount: 2,
    });

    logic.adjustItemQtyLocal({ id: 101, quantity: 2 }, 1);
    await logic.handleButtonClick();

    expect(updateQtyMutateAsyncMock).toHaveBeenCalledTimes(1);
    expect(requestConfirmationMock).not.toHaveBeenCalled();
    expect(submitOrderMock).not.toHaveBeenCalled();
    expect(routerPushMock).toHaveBeenCalledWith(
      expect.objectContaining({
        path: expect.stringContaining('/place-order'),
        query: expect.objectContaining({ shopId: '10', step: '1' }),
      }),
    );
  });
});
