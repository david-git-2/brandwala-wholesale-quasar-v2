import { describe, expect, it, vi, beforeEach } from 'vitest';
import { mount } from '@vue/test-utils';
import { computed, defineComponent, nextTick, ref } from 'vue';
import type { ProfileCashbookBundleRow } from 'src/modules/people/types/profileCashbookBundle';

const mockBundles = ref<ProfileCashbookBundleRow[]>([]);
const mockBundlesPending = ref(false);
const mockLoadError = ref<string | null>(null);
const mockGoToCashMovement = vi.fn();
const mockGoBack = vi.fn();
const mockSubmitMovement = vi.fn();

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: vi.fn() },
}));

vi.mock('src/modules/people/composables/useProfileCashMovementLegData', () => ({
  useProfileCashMovementLegData: () => ({
    points: computed(() => [
      { id: 10, cashbook_account_id: 0, tenant_id: 1, code: 'main', name: 'Main', is_active: true, default_currency_code: 'BDT' },
    ]),
    bundles: computed(() => mockBundles.value),
    loading: computed(() => mockBundlesPending.value),
    bundlesPending: computed(() => mockBundlesPending.value),
    loadError: computed(() => mockLoadError.value),
    currencyOptions: computed(() => [{ label: 'BDT (৳)', value: 'BDT' }]),
    locationOptions: computed(() => [{ label: 'Main', value: 10 }]),
    bundlesForPointAndCurrency: (locationId: number | null, currencyCode: string) => {
      if (locationId == null) return [];
      const ccy = currencyCode.trim().toUpperCase();
      return mockBundles.value.filter(
        (b) => b.cashLocationId === locationId && b.currencyCode === ccy,
      );
    },
    pointById: () => null,
    refetch: vi.fn(),
    cashbookAccountId: computed(() => null),
  }),
}));

vi.mock('src/modules/finance/submodules/bills_pays/composables/useWholesalePaymentMethodMeta', () => ({
  useWholesalePaymentMethodMeta: () => ({
    loadingPaymentMeta: ref(false),
    methodOptions: ref([{ code: 'cash', label: 'Cash', value: 'cash' }]),
  }),
}));

vi.mock('src/modules/people/composables/useProfileCashMovementNav', () => ({
  useProfileCashMovementNav: () => ({
    goToCashMovement: mockGoToCashMovement,
  }),
}));

vi.mock('src/modules/people/composables/useProfileCashMovementPage', () => ({
  useProfileCashMovementPage: () => ({
    operatingTenantId: computed(() => 1),
    booksTenantId: computed(() => 1),
    routeEntityType: computed(() => 'pp_customer'),
    entityId: computed(() => 42),
    profileId: ref(99),
    profileLoading: ref(false),
    profileLoadError: ref(null),
    partyName: computed(() => 'Akash'),
    pageReady: computed(() => true),
    returnPath: computed(() => '/demo/app/proxy-purchase?tab=people'),
    goBack: mockGoBack,
    movementMutation: { isPending: ref(false) },
    submitMovement: mockSubmitMovement,
  }),
}));

import { useProfileCashWithdrawPageForm } from '../../composables/useProfileCashWithdrawPageForm';
import ProfileCashWithdrawPage from '../ProfileCashWithdrawPage.vue';

function mountPage() {
  return mount(ProfileCashWithdrawPage, {
    global: {
      stubs: {
        QPage: { template: '<div><slot /></div>' },
        QCard: { template: '<div><slot /></div>' },
        QSpinner: { template: '<div data-test="spinner" />' },
        QInput: { template: '<input />' },
        QSelect: { template: '<div />' },
        QIcon: { template: '<span />' },
        QPopupProxy: { template: '<div />' },
        QDate: { template: '<div />' },
        TfBtn: {
          props: ['label', 'disable', 'loading'],
          emits: ['click'],
          template: '<button :disabled="disable" @click="$emit(\'click\')">{{ label }}</button>',
        },
        TfEmptyState: {
          props: ['title', 'message'],
          template: '<div><h2>{{ title }}</h2><p>{{ message }}</p><slot /></div>',
        },
        BillDialogField: { template: '<div><slot /></div>' },
        ProfileCashMovementLegPicker: { template: '<div data-test="leg-picker" />' },
      },
    },
  });
}

describe('ProfileCashWithdrawPage & useProfileCashWithdrawPageForm', () => {
  beforeEach(() => {
    mockBundles.value = [];
    mockBundlesPending.value = false;
    mockLoadError.value = null;
    mockGoToCashMovement.mockReset();
    mockGoBack.mockReset();
    mockSubmitMovement.mockReset();
  });

  it('shows empty-balance UI first when the account has no money or only 0-balance bundles', () => {
    mockBundles.value = [
      {
        bundleId: 1,
        cashLocationId: 10,
        locationCode: 'main',
        locationName: 'Main',
        deskPointId: 10,
        currencyCode: 'BDT',
        amount: 0,
        booksRate: 1,
      },
    ];

    const wrapper = mountPage();
    expect(wrapper.find('[data-test="profile-cash-withdraw-empty"]').exists()).toBe(true);
    expect(wrapper.text()).toContain('No money available to withdraw');
    expect(wrapper.find('[data-test="leg-picker"]').exists()).toBe(false);
    expect(wrapper.find('[data-test="profile-cash-withdraw-submit"]').exists()).toBe(false);
  });

  it('navigates to deposit when clicking Deposit money in the empty-balance state', async () => {
    mockBundles.value = [];
    const wrapper = mountPage();

    await wrapper.find('[data-test="profile-cash-withdraw-empty-deposit"]').trigger('click');

    expect(mockGoToCashMovement).toHaveBeenCalledWith({
      kind: 'deposit',
      entityType: 'pp_customer',
      entityId: 42,
      partyName: 'Akash',
      returnTo: '/demo/app/proxy-purchase?tab=people',
    });
  });

  it('shows available balances and the withdraw form when the account has money', () => {
    mockBundles.value = [
      {
        bundleId: 5,
        cashLocationId: 10,
        locationCode: 'main',
        locationName: 'Main',
        deskPointId: 10,
        currencyCode: 'BDT',
        amount: 250,
        booksRate: 1,
      },
    ];

    const wrapper = mountPage();
    expect(wrapper.find('[data-test="profile-cash-withdraw-empty"]').exists()).toBe(false);
    expect(wrapper.find('[data-test="profile-cash-withdraw-balances"]').text()).toContain('250');
    expect(wrapper.find('[data-test="leg-picker"]').exists()).toBe(true);
    expect(wrapper.find('[data-test="profile-cash-withdraw-submit"]').exists()).toBe(true);
  });

  it('blocks submit when requested withdrawal exceeds selected bundle balance and auto-picks available currency', async () => {
    mockBundles.value = [
      {
        bundleId: 7,
        cashLocationId: 10,
        locationCode: 'main',
        locationName: 'Main',
        deskPointId: 10,
        currencyCode: 'GBP',
        amount: 50,
        booksRate: 155,
      },
    ];

    let form!: ReturnType<typeof useProfileCashWithdrawPageForm>;
    const Harness = defineComponent({
      setup() {
        form = useProfileCashWithdrawPageForm({
          pageReady: ref(true),
          profileId: ref(99),
          booksTenantId: ref(1),
        });
        return () => null;
      },
    });

    mount(Harness);
    await nextTick();

    expect(form.profileLegCurrency.value).toBe('GBP');
    form.profileLegLocationPointId.value = 10;
    form.profileLegBundleId.value = 7;
    form.amount.value = 100;
    await nextTick();

    expect(form.submitDisabledReason.value).toContain('Exceeds available balance');

    form.amount.value = 50;
    await nextTick();

    expect(form.submitDisabledReason.value).toBeNull();
  });
});
