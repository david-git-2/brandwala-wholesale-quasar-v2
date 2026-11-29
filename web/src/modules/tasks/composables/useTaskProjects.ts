import { useMutation, useQuery, useQueryClient } from '@tanstack/vue-query';
import { computed } from 'vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { showErrorNotification, showSuccessNotification } from 'src/utils/appFeedback';
import { tasksRepository } from '../repositories/tasksRepository';
import { tasksQueryKeys } from '../shared/queryKeys/tasksQueryKeys';

export function useTaskProjects() {
  const queryClient = useQueryClient();
  const authStore = useAuthStore();
  const tenantId = computed(() => authStore.selectedTenant?.id ?? null);

  const projectsQuery = useQuery({
    queryKey: computed(() => tasksQueryKeys.projects(tenantId.value)),
    queryFn: () => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      return tasksRepository.listTaskProjects(tid);
    },
    enabled: computed(() => tenantId.value != null && tenantId.value > 0),
    staleTime: 60_000,
    gcTime: 10 * 60_000,
  });

  const invalidateProjectsAndTasks = () => {
    void queryClient.invalidateQueries({
      queryKey: tasksQueryKeys.projects(tenantId.value),
    });
    void queryClient.invalidateQueries({
      queryKey: tasksQueryKeys.lists(tenantId.value),
    });
  };

  const createProject = useMutation({
    mutationFn: async ({ name, slug }: { name: string; slug: string }) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      return tasksRepository.createTaskProject({ tenantId: tid, name, slug });
    },
    onSuccess: () => {
      showSuccessNotification('Project created.');
      invalidateProjectsAndTasks();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not create project.';
      showErrorNotification(message);
    },
  });

  const updateProject = useMutation({
    mutationFn: async ({
      projectId,
      name,
      slug,
    }: {
      projectId: number;
      name: string;
      slug: string;
    }) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      return tasksRepository.updateTaskProject({ tenantId: tid, projectId, name, slug });
    },
    onSuccess: () => {
      showSuccessNotification('Project updated.');
      invalidateProjectsAndTasks();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not update project.';
      showErrorNotification(message);
    },
  });

  const deleteProject = useMutation({
    mutationFn: async (projectId: number) => {
      const tid = tenantId.value;
      if (!tid) throw new Error('Tenant not ready.');
      await tasksRepository.deleteTaskProject({ tenantId: tid, projectId });
    },
    onSuccess: () => {
      showSuccessNotification('Project deleted.');
      invalidateProjectsAndTasks();
    },
    onError: (error: unknown) => {
      const message = error instanceof Error ? error.message : 'Could not delete project.';
      showErrorNotification(message);
    },
  });

  return {
    projectsQuery,
    projects: computed(() => projectsQuery.data.value ?? []),
    createProject,
    updateProject,
    deleteProject,
  };
}
