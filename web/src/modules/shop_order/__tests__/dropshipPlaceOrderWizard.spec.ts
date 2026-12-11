import { nextTick, ref } from 'vue';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  routerPushMock,
  routerReplaceMock,
  showErrorNotificationMock,
  getByPhoneMock,
  submitMutateAsyncMock,
  submitPendingState,
  updateQtyMutateAsyncMock,
  updatePriceMutateAsyncMock,
  updateDeliveryDetailsMutateAsyncMock,
  reviewCartRef,
  reviewItemsRef,
  lockItemsRef,
  dropshipFlowLeaveGuardArgs,
} = vi.hoisted(() => ({
  routerPushMock: vi.fn(),
  routerReplaceMock: vi.fn(),
  showErrorNotificationMock: vi.fn(),
  getByPhoneMock: vi.fn(),
  submitMutateAsyncMock: vi.fn(),
  submitPendingState: { ref: null as ReturnType<typeof ref<boolean>> | null },
  updateQtyMutateAsyncMock: vi.fn(),
  updatePriceMutateAsyncMock: vi.fn(),
  updateDeliveryDetailsMutateAsyncMock: vi.fn(),
  reviewCartRef: { value: null as any },
  reviewItemsRef: { value: [] as any[] },
  lockItemsRef: { value: [] as any[] },
  dropshipFlowLeaveGuardArgs: [] as any[],
}));

vi.mock('vue-router', () => ({
  useRoute: () => ({ params: { tenantSlug: 'acme' }, query: { shopId: '10', step: '1' } }),
  useRouter: () => ({ push: routerPushMock, replace: routerReplaceMock }),
}));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: (k: string) => k }),
}));

vi.mock('quasar', () => ({
  useQuasar: () => ({ screen: { lt: { sm: false } } }),
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => ({ tenantId: 1 }),
}));

vi.mock('src/modules/people/submodules/customer/stores/recipientProfileStore', () => ({
  useRecipientProfileStore: () => ({ getByPhone: getByPhoneMock }),
}));

vi.mock('src/utils/appFeedback', () => ({
  showErrorNotification: showErrorNotificationMock,
}));

vi.mock('src/composables/useUnsavedLeaveGuard', () => ({
  useUnsavedLeaveGuard: vi.fn(),
}));

vi.mock('../composables/useDropshipOrderFlowLeaveGuard', () => ({
  useDropshipOrderFlowLeaveGuard: (opts: any) => {
    dropshipFlowLeaveGuardArgs.push(opts);
  },
}));

vi.mock('../composables/useActiveShopCartsQuery', () => ({
  useActiveShopCartsQuery: () => ({
    data: ref([{ shop_id: 10, shop_type: 'dropship' }]),
    isLoading: ref(false),
  }),
}));

vi.mock('../composables/useDropshipShopCartQuery', () => ({
  useDropshipShopCartQuery: () => ({
    items: lockItemsRef,
    isLoading: ref(false),
    isError: ref(false),
    currencySymbol: ref('৳'),
    refetch: vi.fn(),
    getPurchaseUnitAmount: (item: any) => Number(item.purchase_price ?? 200),
  }),
}));

vi.mock('../composables/useDropshipReviewCartQuery', () => ({
  useDropshipReviewCartQuery: () => ({
    cart: reviewCartRef,
    items: reviewItemsRef,
    isLoading: ref(false),
    isError: ref(false),
    currencySymbol: ref('৳'),
    totalUnits: ref(2),
    resellSubtotal: ref(1600),
    hasFloorViolation: ref(false),
    refetch: vi.fn(),
    getResellUnitAmount: (item: any) => Number(item.resell_price ?? 800),
    getPurchaseUnitAmount: (item: any) => Number(item.purchase_price ?? 200),
    getMinResellAmount: (item: any) => Number(item.min_resell_price ?? 500),
    getRequestedResellDiscountAmount: (item: any) =>
      item.requested_resell_discount_price?.amount ?? item.requested_resell_discount_price ?? null,
  }),
}));

vi.mock('../composables/useShopCartMutations', () => ({
  useShopCartMutations: () => ({
    updateQtyMutation: { isPending: ref(false), mutateAsync: updateQtyMutateAsyncMock },
    removeItemMutation: { isPending: ref(false), mutateAsync: vi.fn() },
    updatePriceMutation: { isPending: ref(false), mutateAsync: updatePriceMutateAsyncMock },
    updateDeliveryDetailsMutation: {
      isPending: ref(false),
      mutateAsync: updateDeliveryDetailsMutateAsyncMock,
    },
  }),
}));

vi.mock('../composables/useBDAddressOptions', () => ({
  useBDAddressOptions: () => ({
    districtOptions: ref([]),
    thanaOptions: ref([]),
    postcodeOptions: ref([]),
    loadInitialDistricts: vi.fn(),
    updateThanaList: vi.fn(),
    updatePostcodeList: vi.fn(),
    filterDistrict: vi.fn(),
    filterThana: vi.fn(),
    filterPostcode: vi.fn(),
    createPostcode: vi.fn(),
  }),
}));

vi.mock('../composables/useSubmitDropshipOrderMutation', () => ({
  useSubmitDropshipOrderMutation: () => {
    const isPending = ref(false);
    submitPendingState.ref = isPending;
    return {
      isPending,
      mutateAsync: submitMutateAsyncMock,
    };
  },
}));

import { useDropshipPlaceOrderWizard } from '../composables/useDropshipPlaceOrderWizard';

const makeReviewItem = (overrides: Record<string, any> = {}) => ({
  id: 1,
  name: 'Dropship Tee',
  image_url: null,
  quantity: 2,
  purchase_price: 200,
  resell_price: 800,
  min_resell_price: 500,
  requested_resell_discount_price: null,
  resell_discount_request_reason: null,
  ...overrides,
});

describe('useDropshipPlaceOrderWizard (ShopDropshipPlaceOrderPage.vue)', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    if (submitPendingState.ref) submitPendingState.ref.value = false;
    dropshipFlowLeaveGuardArgs.length = 0;
    lockItemsRef.value = [{ id: 1, quantity: 2 }];
    reviewItemsRef.value = [makeReviewItem()];
    reviewCartRef.value = {
      id: 50,
      tenant_id: 1,
      delivery_details: null,
      charges: {
        print_charge_amount: 20,
        packing_charge_amount: 30,
        is_prepaid: false,
        discount_amount: 0,
        delivery_instructions: null,
      },
    };
  });

  it('TC-PRC-01: Step 2 blocks advancement when resell price is below minResellPrice', async () => {
    const w = useDropshipPlaceOrderWizard();
    w.currentStep.value = 2;
    w.updateResellPriceLocal(1, 450);

    expect(w.reviewSummary.value.hasFloorViolation).toBe(true);
    await w.goNext();

    expect(showErrorNotificationMock).toHaveBeenCalledWith('shop.cart_price_below_floor');
    expect(w.currentStep.value).toBe(2);
  });

  it('TC-PRC-02: computes effective resell total and pending discount flag when discount is requested', () => {
    reviewItemsRef.value = [
      makeReviewItem({
        quantity: 2,
        resell_price: 800,
        requested_resell_discount_price: 720,
      }),
    ];

    const w = useDropshipPlaceOrderWizard();
    expect(w.hasPendingDiscountRequests.value).toBe(true);
    expect(w.columnTotals.value.resellTotal).toBe(1440);
    expect(w.costSummary.value.resellTotal).toBe(1440);
    expect(w.costSummary.value.actualResellTotal).toBe(1600);
  });

  it('TC-PRC-03: computes merchantDeductions from printCharge + packingCharge regardless of delivery/COD toggles', () => {
    const w = useDropshipPlaceOrderWizard();
    expect(w.costSummary.value.merchantDeductions).toBe(50); // 20 + 30
    w.recipientPaysDelivery.value = false;
    w.recipientPaysCod.value = false;
    // deliveryCharge and codCharge are 0 at checkout time
    expect(w.costSummary.value.merchantDeductions).toBe(50);
  });

  it('TC-DLV-01: phone blur lookup matches 011 prefix while Step 3 validation rejects non-013..019', async () => {
    getByPhoneMock.mockResolvedValue({ name: 'Test', address: 'Road 1' });
    const w = useDropshipPlaceOrderWizard();
    w.currentStep.value = 3;

    w.customerForm.recipientPhone = '01112345678';
    await w.onRecipientPhoneBlur();
    expect(getByPhoneMock).toHaveBeenCalledWith(1, '01112345678');

    w.customerForm.recipientName = 'Test';
    w.customerForm.shippingAddress = 'Road 1';
    await w.goNext();

    expect(showErrorNotificationMock).toHaveBeenCalledWith('shop.dropship_delivery_form_hint');
    expect(w.currentStep.value).toBe(3);
  });

  it('TC-DLV-02 & TC-DLV-05: valid 017 phone hydrates form and strips legacy address suffix', async () => {
    getByPhoneMock.mockResolvedValue({
      name: 'Rahim',
      secondary_phone: '01811111111',
      address: 'House 12\nThana: Savar, District: Dhaka, Post Code: 1340',
      district: 'Dhaka',
      thana: 'Savar',
    });

    const w = useDropshipPlaceOrderWizard();
    w.currentStep.value = 3;
    w.customerForm.recipientPhone = '01712345678';
    await w.onRecipientPhoneBlur();

    expect(w.customerForm.recipientName).toBe('Rahim');
    expect(w.customerForm.shippingAddress).toBe('House 12');
    expect(w.customerForm.district).toBe('Dhaka');
    expect(w.customerForm.thana).toBe('Savar');
    expect(w.customerForm.postCode).toBe('1340');

    await w.goNext();
    expect(w.currentStep.value).toBe(4);
  });

  it('TC-DLV-03: editing a looked-up phone clears hydrated customer fields', async () => {
    getByPhoneMock.mockResolvedValue({
      name: 'Rahim',
      address: 'House 12',
      district: 'Dhaka',
      thana: 'Savar',
    });

    const w = useDropshipPlaceOrderWizard();
    w.customerForm.recipientPhone = '01712345678';
    await w.onRecipientPhoneBlur();
    expect(w.customerForm.recipientName).toBe('Rahim');

    w.customerForm.recipientPhone = '01712345679';
    await nextTick();

    expect(w.customerForm.recipientName).toBe('');
    expect(w.customerForm.shippingAddress).toBe('');
    expect(w.customerForm.district).toBe('');
  });

  it('TC-DLV-06: hydrates delivery_details once per cart without persisting, and persists on Step 3 Next', async () => {
    reviewCartRef.value = {
      id: 50,
      tenant_id: 1,
      delivery_details: {
        recipient_name: 'Saved User',
        recipient_phone: '01712345678',
        shipping_address: 'Saved Road 5',
      },
      charges: {
        print_charge_amount: 20,
        packing_charge_amount: 30,
        is_prepaid: false,
        discount_amount: 0,
        delivery_instructions: null,
      },
    };

    const w = useDropshipPlaceOrderWizard();
    await nextTick();

    expect(w.customerForm.recipientName).toBe('Saved User');
    expect(updateDeliveryDetailsMutateAsyncMock).not.toHaveBeenCalled();

    w.currentStep.value = 3;
    await w.goNext();
    expect(updateDeliveryDetailsMutateAsyncMock).toHaveBeenCalledTimes(1);
  });

  it('TC-IDM-01 & TC-CNV-03: disables canPlaceOrder while submitting, skips leave guard, and routes on submit', async () => {
    submitMutateAsyncMock.mockResolvedValue({ data: { order_id: 901 } });

    const w = useDropshipPlaceOrderWizard();
    w.customerForm.recipientName = 'Karim';
    w.customerForm.recipientPhone = '01712345678';
    w.customerForm.shippingAddress = 'House 10';
    w.termsAccepted.value = true;

    expect(w.canPlaceOrder.value).toBe(true);

    submitPendingState.ref!.value = true;
    expect(w.canPlaceOrder.value).toBe(false);
    await w.submitOrder();
    expect(submitMutateAsyncMock).not.toHaveBeenCalled();

    submitPendingState.ref!.value = false;
    await w.submitOrder();

    expect(submitMutateAsyncMock).toHaveBeenCalledTimes(1);
    expect(dropshipFlowLeaveGuardArgs[0].skip.value).toBe(true);
    expect(routerPushMock).toHaveBeenCalledTimes(1);
  });
});
