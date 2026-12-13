import { computed, ref } from 'vue';
import { useQuery } from '@tanstack/vue-query';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { cashInReportRepository } from '../repositories/cashInReportRepository';
import {
  addBooksCalendarDays,
  formatBooksCalendarDate,
  startOfBooksCalendarMonth,
} from '../utils/booksCalendarDate';

export function useCashInReport() {
  const authStore = useAuthStore();
  const tenantId = computed(() => authStore.selectedTenant?.id ?? null);

  const preset = ref<'today' | 'week' | 'month' | 'custom'>('today');
  const startDate = ref<string | null>(null);
  const endDate = ref<string | null>(null);
  const selectedMethod = ref<string | null>(null);

  const todayStr = formatBooksCalendarDate();
  startDate.value = todayStr;
  endDate.value = todayStr;

  const isEnabled = computed(() => Boolean(tenantId.value && tenantId.value > 0));

  const queryParams = computed(() => ({
    tenantId: tenantId.value || 0,
    startDate: startDate.value,
    endDate: endDate.value,
  }));

  const query = useQuery({
    queryKey: computed(() => ['reporting_treasury', 'cashIn', queryParams.value] as const),
    queryFn: () => cashInReportRepository.fetchCashInReport(queryParams.value),
    enabled: isEnabled,
    staleTime: 1000 * 30,
  });

  function setPreset(p: 'today' | 'week' | 'month' | 'custom') {
    preset.value = p;
    const today = formatBooksCalendarDate();
    if (p === 'today') {
      startDate.value = today;
      endDate.value = today;
    } else if (p === 'week') {
      startDate.value = addBooksCalendarDays(today, -7);
      endDate.value = today;
    } else if (p === 'month') {
      startDate.value = startOfBooksCalendarMonth();
      endDate.value = today;
    }
  }

  const filteredEntries = computed(() => {
    const all = query.data.value?.entries || [];
    if (!selectedMethod.value) return all;
    return all.filter((e) => e.method === selectedMethod.value);
  });

  function exportCsv() {
    if (query.data.value) {
      cashInReportRepository.exportCashInToCsv(query.data.value);
    }
  }

  return {
    report: computed(() => query.data.value ?? null),
    entries: filteredEntries,
    allEntries: computed(() => query.data.value?.entries || []),
    byMethod: computed(() => query.data.value?.by_method || []),
    cashInTotal: computed(() => query.data.value?.cash_in_total || 0),
    entryCount: computed(() => query.data.value?.entry_count || 0),
    isLoading: query.isLoading,
    isError: query.isError,
    error: query.error,
    preset,
    startDate,
    endDate,
    selectedMethod,
    setPreset,
    exportCsv,
    refetch: query.refetch,
  };
}
