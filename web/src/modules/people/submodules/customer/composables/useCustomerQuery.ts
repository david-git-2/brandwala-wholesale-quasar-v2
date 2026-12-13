import { useQuery, useInfiniteQuery, useMutation, useQueryClient } from '@tanstack/vue-query';
import { computed, type Ref } from 'vue';
import { customerRepository } from '../repositories/customerRepository';
import { customerQueryKeys } from '../services/customerQueryKeys';
import { useCustomerAccountsStore } from '../stores/customerAccountsStore';
import type {
  CreateCustomerInput,
  UpdateCustomerInput,
  CustomerAccount,
  CustomerGroupMemberCreateInput,
  CustomerGroupMemberUpdateInput,
} from '../types/customer';

export function useInfiniteCustomerListQuery(
  tenantId: Ref<number | null | undefined>,
  search?: Ref<string | undefined>,
  pageSize = 20,
) {
  const query = useInfiniteQuery({
    queryKey: computed(() => [
      ...customerQueryKeys.root,
      'infinite',
      tenantId.value ?? null,
      search?.value ?? '',
      pageSize,
    ]),
    queryFn: async ({ pageParam = 1 }) => {
      if (!tenantId.value) {
        return {
          data: [],
          meta: { total: 0, page: 1, pageSize, totalPages: 0 },
        };
      }
      return customerRepository.listCustomersPaginated(tenantId.value, {
        search: search?.value,
        page: pageParam as number,
        pageSize,
      });
    },
    getNextPageParam: (lastPage) => {
      const { page, totalPages } = lastPage.meta;
      return page < totalPages ? page + 1 : undefined;
    },
    initialPageParam: 1,
    enabled: computed(() => !!tenantId.value),
    staleTime: 30 * 1000,
  });

  const customers = computed<CustomerAccount[]>(() => {
    const pages = query.data.value?.pages ?? [];
    const seen = new Set<number>();
    const items: CustomerAccount[] = [];
    for (const p of pages) {
      for (const c of p.data) {
        if (!seen.has(c.customer_group_id)) {
          seen.add(c.customer_group_id);
          items.push(c);
        }
      }
    }
    return items;
  });

  const totalCustomers = computed(() => query.data.value?.pages?.[0]?.meta.total ?? 0);
  const hasMore = computed(() => query.hasNextPage.value ?? false);

  return {
    ...query,
    customers,
    totalCustomers,
    hasMore,
  };
}

export function useCustomerListQuery(
  tenantId: Ref<number | null | undefined>,
  search?: Ref<string | undefined>,
  page?: Ref<number>,
  pageSize?: Ref<number>,
) {
  return useQuery({
    queryKey: computed(() =>
      customerQueryKeys.list(
        tenantId.value ?? null,
        search?.value,
        page?.value,
        pageSize?.value,
      ),
    ),
    queryFn: () => {
      if (!tenantId.value) {
        return {
          data: [],
          meta: { total: 0, page: 1, pageSize: pageSize?.value ?? 20, totalPages: 0 },
        };
      }
      return customerRepository.listCustomersPaginated(tenantId.value, {
        search: search?.value,
        page: page?.value ?? 1,
        pageSize: pageSize?.value ?? 20,
      });
    },
    enabled: computed(() => !!tenantId.value),
    staleTime: 60 * 1000,
    placeholderData: (prev) => prev,
  });
}

export function useCustomerMembersQuery(
  tenantId: Ref<number | null | undefined>,
  customerGroupId: Ref<number | null | undefined>,
) {
  return useQuery({
    queryKey: computed(() =>
      customerQueryKeys.members(tenantId.value ?? null, customerGroupId.value ?? null),
    ),
    queryFn: () => {
      if (!tenantId.value || !customerGroupId.value) return [];
      return customerRepository.listCustomerMembers(tenantId.value, customerGroupId.value);
    },
    enabled: computed(() => !!tenantId.value && !!customerGroupId.value),
    staleTime: 30 * 1000,
  });
}

export function useCustomerAccountQuery(
  tenantId: Ref<number | null | undefined>,
  customerGroupId: Ref<number | null | undefined>,
  enabled?: Ref<boolean>,
) {
  return useQuery({
    queryKey: computed(() =>
      customerQueryKeys.account(tenantId.value ?? null, customerGroupId.value ?? null),
    ),
    queryFn: () => {
      if (!tenantId.value || !customerGroupId.value) {
        throw new Error('Tenant and customer group are required.');
      }
      return customerRepository.getCustomerAccountSummary(tenantId.value, customerGroupId.value);
    },
    enabled: computed(
      () => !!tenantId.value && !!customerGroupId.value && (enabled?.value ?? true),
    ),
    staleTime: 30 * 1000,
  });
}

export function useCustomerMutations() {
  const queryClient = useQueryClient();

  const createCustomerMutation = useMutation({
    mutationFn: (input: CreateCustomerInput) => customerRepository.createCustomer(input),
    onSuccess: (account, input) => {
      useCustomerAccountsStore().upsertAccount(input.tenant_id, account);
      void queryClient.invalidateQueries({
        queryKey: customerQueryKeys.root,
      });
    },
  });

  const updateCustomerMutation = useMutation({
    mutationFn: (input: UpdateCustomerInput) => customerRepository.updateCustomer(input),
    onSuccess: () => {
      void queryClient.invalidateQueries({
        queryKey: customerQueryKeys.root,
      });
    },
  });

  const createMemberMutation = useMutation({
    mutationFn: (input: CustomerGroupMemberCreateInput) =>
      customerRepository.createCustomerMember(input),
    onSuccess: (_, variables) => {
      void queryClient.invalidateQueries({
        queryKey: customerQueryKeys.members(variables.tenant_id, variables.customer_group_id),
      });
      void queryClient.invalidateQueries({
        queryKey: customerQueryKeys.root,
      });
    },
  });

  const updateMemberMutation = useMutation({
    mutationFn: (input: CustomerGroupMemberUpdateInput) =>
      customerRepository.updateCustomerMember(input),
    onSuccess: (_, variables) => {
      void queryClient.invalidateQueries({
        queryKey: customerQueryKeys.members(variables.tenant_id, variables.customer_group_id),
      });
      void queryClient.invalidateQueries({
        queryKey: customerQueryKeys.root,
      });
    },
  });

  const deleteMemberMutation = useMutation({
    mutationFn: (payload: { tenant_id: number; id: number; customer_group_id: number }) =>
      customerRepository.deleteCustomerMember(
        payload.tenant_id,
        payload.customer_group_id,
        payload.id,
      ),
    onSuccess: (_, variables) => {
      void queryClient.invalidateQueries({
        queryKey: customerQueryKeys.members(variables.tenant_id, variables.customer_group_id),
      });
      void queryClient.invalidateQueries({
        queryKey: customerQueryKeys.root,
      });
    },
  });

  const deleteCustomerGroupMutation = useMutation({
    mutationFn: (input: { id: number; tenant_id: number }) =>
      customerRepository.deleteCustomerGroup(input.id),
    onSuccess: (_, input) => {
      useCustomerAccountsStore().removeAccount(input.tenant_id, input.id);
      void queryClient.invalidateQueries({
        queryKey: customerQueryKeys.root,
      });
    },
  });

  return {
    createCustomerMutation,
    updateCustomerMutation,
    deleteCustomerGroupMutation,
    createMemberMutation,
    updateMemberMutation,
    deleteMemberMutation,
  };
}
