import { useMutation, useQueryClient } from '@tanstack/vue-query';
import { computed } from 'vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import { tasksRepository } from '../repositories/tasksRepository';
import { tasksQueryKeys } from '../shared/queryKeys/tasksQueryKeys';
import type { CreateTaskParams, TaskStatus, UpdateTaskParams } from '../types';

export type CreateTaskInput = Omit<CreateTaskParams, 'tenantId'>;
export type UpdateTaskInput = Omit<UpdateTaskParams, 'tenantId'>;

export function useTaskMutations() {
  const queryClient = useQueryClient();
  const authStore = useAuthStore();
  const tenantId = computed(() => authStore.selectedTenant?.id ?? null);

  const invalidateTasks = () => {
    void queryClient.invalidateQueries({
      queryKey: tasksQueryKeys.lists(tenantId.value),
    });
  };

  const createTask = useMutation({
    mutationFn: async (input: CreateTaskInput) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      return tasksRepository.createTask({ ...input, tenantId: tid });
    },
    onSuccess: () => {
      showSuccessNotification('Entry created.');
      invalidateTasks();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not create entry.';
      showErrorNotification(message);
    },
  });

  const updateTask = useMutation({
    mutationFn: async (input: UpdateTaskInput) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      return tasksRepository.updateTask({ ...input, tenantId: tid });
    },
    onSuccess: () => {
      showSuccessNotification('Entry updated.');
      invalidateTasks();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not update entry.';
      showErrorNotification(message);
    },
  });

  const toggleTaskStatus = useMutation({
    mutationFn: async ({ taskId, nextStatus }: { taskId: number; nextStatus: TaskStatus }) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      return tasksRepository.updateTask({
        tenantId: tid,
        taskId,
        status: nextStatus,
      });
    },
    onSuccess: () => {
      invalidateTasks();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not update task status.';
      showErrorNotification(message);
    },
  });

  const softDeleteTask = useMutation({
    mutationFn: async (taskId: number) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      await tasksRepository.softDeleteTask({ tenantId: tid, taskId });
    },
    onSuccess: () => {
      showSuccessNotification('Entry deleted.');
      invalidateTasks();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not delete entry.';
      showErrorNotification(message);
    },
  });

  const bulkSoftDeleteTasks = useMutation({
    mutationFn: async (taskIds: number[]) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      if (taskIds.length === 0) return;
      await Promise.all(
        taskIds.map((taskId) => tasksRepository.softDeleteTask({ tenantId: tid, taskId })),
      );
    },
    onSuccess: (_data, taskIds) => {
      if (taskIds.length > 0) {
        showSuccessNotification(
          taskIds.length === 1 ? 'Entry deleted.' : `${taskIds.length} entries deleted.`,
        );
      }
      invalidateTasks();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not delete entries.';
      showErrorNotification(message);
    },
  });

  return {
    createTask,
    updateTask,
    toggleTaskStatus,
    softDeleteTask,
    bulkSoftDeleteTasks,
  };
}
