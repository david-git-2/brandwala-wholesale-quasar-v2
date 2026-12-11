import { useQuery } from '@tanstack/vue-query';
import { computed, type Ref } from 'vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { ppShipmentRepository } from '../repositories/ppShipmentRepository';
import { ppPurchaseRequestRepository } from '../repositories/ppPurchaseRequestRepository';
import { ppShipmentQueryKeys } from '../shared/queryKeys/ppShipmentQueryKeys';

export function usePpShipmentDetailQuery(shipmentId: Ref<number | null>) {
  const authStore = useAuthStore();
  const tenantId = computed(() => authStore.selectedTenant?.id ?? null);

  const shipmentQuery = useQuery({
    queryKey: computed(() => ppShipmentQueryKeys.detail(tenantId.value, shipmentId.value)),
    queryFn: () => ppShipmentRepository.getShipment(tenantId.value!, shipmentId.value!),
    enabled: computed(
      () => tenantId.value != null && tenantId.value > 0 && shipmentId.value != null && shipmentId.value > 0,
    ),
    staleTime: 0,
    gcTime: 10 * 60_000,
  });

  const linesQuery = useQuery({
    queryKey: computed(() => ppShipmentQueryKeys.lines(tenantId.value, shipmentId.value)),
    queryFn: () =>
      ppPurchaseRequestRepository.listLinesForStaff(tenantId.value!, {
        shipment_id: shipmentId.value!,
      } as any),
    enabled: computed(
      () => tenantId.value != null && tenantId.value > 0 && shipmentId.value != null && shipmentId.value > 0,
    ),
    staleTime: 0,
    gcTime: 10 * 60_000,
  });

  return { shipmentQuery, linesQuery, tenantId };
}