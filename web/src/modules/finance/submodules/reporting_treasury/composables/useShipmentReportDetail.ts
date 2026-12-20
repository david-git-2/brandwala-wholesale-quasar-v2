import { computed, type MaybeRefOrGetter, toValue } from 'vue';
import { useMutation, useQuery, useQueryClient } from '@tanstack/vue-query';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { shipmentReportDetailRepository } from '../repositories/shipmentReportDetailRepository';
import type { UpdateShipmentReportDatesInput } from '../types/shipmentReportDetailTypes';

export const shipmentReportDetailQueryKeys = {
  detail: (tenantId: number, shipmentId: number) =>
    ['reporting_treasury', 'shipment_report_detail', tenantId, shipmentId] as const,
  summary: (tenantId: number, shipmentId: number) =>
    ['reporting_treasury', 'shipment_report_summary', tenantId, shipmentId] as const,
};

const ACTIVE_STALE_MS = 1000 * 60 * 5;

export function useShipmentReportDetail(shipmentId: MaybeRefOrGetter<number | null>) {
  const authStore = useAuthStore();
  const queryClient = useQueryClient();
  const tenantId = computed(() => authStore.selectedTenant?.id ?? null);
  const id = computed(() => toValue(shipmentId));

  const isEnabled = computed(
    () => Boolean(tenantId.value && tenantId.value > 0 && id.value && id.value > 0),
  );

  const summaryQuery = useQuery({
    queryKey: computed(() =>
      shipmentReportDetailQueryKeys.summary(tenantId.value || 0, id.value || 0),
    ),
    queryFn: () =>
      shipmentReportDetailRepository.fetchSummary(tenantId.value || 0, id.value || 0),
    enabled: isEnabled,
    staleTime: (query) => (query.state.data?.header?.is_closed ? Infinity : ACTIVE_STALE_MS),
  });

  const detailQuery = useQuery({
    queryKey: computed(() =>
      shipmentReportDetailQueryKeys.detail(tenantId.value || 0, id.value || 0),
    ),
    queryFn: () =>
      shipmentReportDetailRepository.fetchDetail(tenantId.value || 0, id.value || 0),
    enabled: isEnabled,
    staleTime: ACTIVE_STALE_MS,
  });

  const recalculateMutation = useMutation({
    mutationFn: () =>
      shipmentReportDetailRepository.fetchSummary(tenantId.value || 0, id.value || 0, true),
    onSuccess: async (fresh) => {
      const tid = tenantId.value || 0;
      const sid = id.value || 0;
      queryClient.setQueryData(shipmentReportDetailQueryKeys.summary(tid, sid), fresh);
      // bandwidth-ok: recalculation updates active shipment report detail
      await queryClient.invalidateQueries({
        queryKey: shipmentReportDetailQueryKeys.detail(tid, sid),
      });
    },
  });

  const saveDatesMutation = useMutation({
    mutationFn: (input: UpdateShipmentReportDatesInput) =>
      shipmentReportDetailRepository.updateDates(tenantId.value || 0, id.value || 0, input),
    onSuccess: async (updated) => {
      const tid = tenantId.value || 0;
      const sid = id.value || 0;
      queryClient.setQueryData(shipmentReportDetailQueryKeys.summary(tid, sid), updated);
      // bandwidth-ok: saving dates updates active shipment report detail
      await queryClient.invalidateQueries({
        queryKey: shipmentReportDetailQueryKeys.detail(tid, sid),
      });
    },
  });

  return {
    summary: computed(() => summaryQuery.data.value ?? null),
    detail: computed(() => detailQuery.data.value ?? null),
    isLoading: computed(() => summaryQuery.isLoading.value),
    isDetailLoading: detailQuery.isLoading,
    isFetching: computed(() => summaryQuery.isFetching.value || detailQuery.isFetching.value),
    error: computed(() => summaryQuery.error.value ?? detailQuery.error.value),
    isRecalculating: recalculateMutation.isPending,
    isSavingDates: saveDatesMutation.isPending,
    recalculate: () => recalculateMutation.mutateAsync(),
    saveDates: (input: UpdateShipmentReportDatesInput) => saveDatesMutation.mutateAsync(input),
    refetch: () => Promise.all([summaryQuery.refetch(), detailQuery.refetch()]),
  };
}
