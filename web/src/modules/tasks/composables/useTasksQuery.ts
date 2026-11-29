import { keepPreviousData, useInfiniteQuery } from '@tanstack/vue-query';
import { computed, type Ref } from 'vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { tasksRepository } from '../repositories/tasksRepository';
import { tasksQueryKeys } from '../shared/queryKeys/tasksQueryKeys';
import type { TaskCursor, TaskFilters, TaskItem } from '../types';

const TASKS_PAGE_SIZE = 30;

export function useTasksQuery(filters: Ref<TaskFilters>) {
  const authStore = useAuthStore();
  const tenantId = computed(() => authStore.selectedTenant?.id ?? null);

  const query = useInfiniteQuery({
    queryKey: computed(() => tasksQueryKeys.list(tenantId.value, filters.value)),
    queryFn: async ({ pageParam }) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      const cursor = (pageParam as TaskCursor | null | undefined) ?? null;
      return tasksRepository.listTasksCursor({
        tenantId: tid,
        filters: filters.value,
        cursor,
        limit: TASKS_PAGE_SIZE,
      });
    },
    getNextPageParam: (lastPage) => lastPage.nextCursor ?? undefined,
    initialPageParam: null as TaskCursor | null,
    enabled: computed(() => tenantId.value != null && tenantId.value > 0),
    placeholderData: keepPreviousData,
    staleTime: 30_000,
    refetchOnWindowFocus: false,
  });

  const items = computed<TaskItem[]>(() => {
    const pages = query.data.value?.pages ?? [];
    const seen = new Set<number>();
    const rows: TaskItem[] = [];
    for (const page of pages) {
      for (const item of page.items) {
        if (seen.has(item.id)) continue;
        seen.add(item.id);
        rows.push(item);
      }
    }
    return rows;
  });

  return {
    ...query,
    items,
  };
}
