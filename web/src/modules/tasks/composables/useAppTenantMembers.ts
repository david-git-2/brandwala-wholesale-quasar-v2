import { useQuery } from '@tanstack/vue-query';
import { computed } from 'vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { tasksRepository } from '../repositories/tasksRepository';
import { tasksQueryKeys } from '../shared/queryKeys/tasksQueryKeys';

export function useAppTenantMembers() {
  const authStore = useAuthStore();
  const tenantId = computed(() => authStore.selectedTenant?.id ?? null);

  const membersQuery = useQuery({
    queryKey: computed(() => tasksQueryKeys.appMembers(tenantId.value)),
    queryFn: () => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      return tasksRepository.listAppTenantMembers(tid);
    },
    enabled: computed(() => tenantId.value != null && tenantId.value > 0),
    staleTime: 60_000,
    gcTime: 10 * 60_000,
  });

  return {
    membersQuery,
    members: computed(() => membersQuery.data.value ?? []),
  };
}
