import { supabase } from 'src/boot/supabase';
import type {
  CustomerAccount,
  CustomerListPageResult,
  CreateCustomerInput,
  UpdateCustomerInput,
  CustomerGroupMember,
  CustomerGroupMemberCreateInput,
  CustomerGroupMemberUpdateInput,
  CustomerAccountSummary,
} from '../types/customer';

const isGroupNameTaken = async (
  tenantId: number,
  groupName: string,
  excludeCustomerGroupId?: number,
): Promise<boolean> => {
  const trimmed = groupName.trim();
  if (!trimmed) return false;

  const { data, error } = await supabase.rpc('find_customer_create_conflict', {
    p_tenant_id: tenantId,
    p_phone: null,
    p_phone_country_code: null,
    p_group_name: trimmed,
    p_exclude_customer_group_id: excludeCustomerGroupId ?? null,
  });

  if (error) {
    throw error;
  }

  const row = (data ?? {}) as { name_group_name?: string | null };
  return !!row.name_group_name;
};

const listCustomers = async (tenantId: number, search?: string): Promise<CustomerAccount[]> => {
  const { data, error } = await supabase.rpc('list_customer_accounts', {
    p_tenant_id: tenantId,
    p_search: search?.trim() || null,
  });

  if (error) {
    throw error;
  }

  return (data as CustomerAccount[] | null) ?? [];
};

const listCustomersPaginated = async (
  tenantId: number,
  options: { page?: number; pageSize?: number; search?: string } = {},
): Promise<CustomerListPageResult> => {
  const { data, error } = await supabase.rpc('list_customer_accounts_paginated', {
    p_tenant_id: tenantId,
    p_page: options.page ?? 1,
    p_page_size: options.pageSize ?? 20,
    p_search: options.search?.trim() || null,
  });

  if (error) {
    throw error;
  }

  const result = (data ?? {}) as {
    data?: CustomerAccount[] | null;
    meta?: {
      total?: number;
      page?: number;
      page_size?: number;
      total_pages?: number;
    };
  };

  return {
    data: (result.data as CustomerAccount[] | null) ?? [],
    meta: {
      total: result.meta?.total ?? 0,
      page: result.meta?.page ?? options.page ?? 1,
      pageSize: result.meta?.page_size ?? options.pageSize ?? 20,
      totalPages: result.meta?.total_pages ?? 0,
    },
  };
};

const deleteCustomerGroup = async (customerGroupId: number): Promise<void> => {
  const { error } = await supabase.rpc('delete_customer_group', { p_id: customerGroupId });
  if (error) {
    throw error;
  }
};

const createCustomer = async (input: CreateCustomerInput): Promise<CustomerAccount> => {
  const { data, error } = await supabase.rpc('create_customer_account', {
    p_tenant_id: input.tenant_id,
    p_group_name: input.group_name.trim(),
    p_phone: input.phone.trim(),
    p_phone_country_code: input.phone_country_code.trim(),
  });

  if (error) {
    throw error;
  }

  if (!data) {
    throw new Error('Customer account was not created.');
  }

  return data as CustomerAccount;
};

const updateCustomer = async (input: UpdateCustomerInput): Promise<void> => {
  const { error } = await supabase.rpc('update_customer_account_for_staff', {
    p_tenant_id: input.tenant_id,
    p_customer_group_id: input.customer_group_id,
    p_group_name: input.group_name.trim(),
    p_phone: input.phone?.trim() || null,
    p_phone_country_code: input.phone_country_code?.trim() || '+880',
    p_address: input.address?.trim() || null,
    p_accent_color: input.accent_color?.trim() || null,
    p_is_active: input.is_active ?? null,
    p_profile_id: input.profile_id ?? null,
    p_admin_name: input.admin_name.trim(),
    p_email: input.email !== undefined ? input.email?.trim() || null : null,
  });

  if (error) throw error;
};

const listCustomerMembers = async (
  tenantId: number,
  customerGroupId: number,
): Promise<CustomerGroupMember[]> => {
  const { data, error } = await supabase.rpc('list_customer_group_members_for_staff', {
    p_tenant_id: tenantId,
    p_customer_group_id: customerGroupId,
  });

  if (error) throw error;
  return (data as CustomerGroupMember[] | null) ?? [];
};

const createCustomerMember = async (
  payload: CustomerGroupMemberCreateInput,
): Promise<CustomerGroupMember> => {
  const { data, error } = await supabase.rpc('create_customer_group_member_for_staff', {
    p_tenant_id: payload.tenant_id,
    p_customer_group_id: payload.customer_group_id,
    p_name: payload.name.trim(),
    p_email: payload.email.trim().toLowerCase(),
    p_role: payload.role,
    p_is_active: payload.is_active,
    p_tenant_role_id: payload.tenant_role_id ?? null,
  });

  if (error) throw error;
  if (!data) throw new Error('Member was not created.');
  return data as CustomerGroupMember;
};

const updateCustomerMember = async (
  payload: CustomerGroupMemberUpdateInput,
): Promise<CustomerGroupMember> => {
  const { data, error } = await supabase.rpc('update_customer_group_member_for_staff', {
    p_tenant_id: payload.tenant_id,
    p_customer_group_id: payload.customer_group_id,
    p_member_id: payload.id,
    p_name: payload.name !== undefined ? payload.name.trim() : null,
    p_email: payload.email !== undefined ? payload.email.trim().toLowerCase() : null,
    p_role: payload.role ?? null,
    p_is_active: payload.is_active ?? null,
    p_tenant_role_id:
      payload.tenant_role_id !== undefined ? payload.tenant_role_id : null,
    p_clear_tenant_role_id:
      payload.tenant_role_id === null && Object.hasOwn(payload, 'tenant_role_id'),
  });

  if (error) throw error;
  if (!data) throw new Error('Member was not updated.');
  return data as CustomerGroupMember;
};

const deleteCustomerMember = async (
  tenantId: number,
  customerGroupId: number,
  memberId: number,
): Promise<void> => {
  const { error } = await supabase.rpc('delete_customer_group_member_for_staff', {
    p_tenant_id: tenantId,
    p_customer_group_id: customerGroupId,
    p_member_id: memberId,
  });
  if (error) throw error;
};

const findAdminEmailConflict = async (tenantId: number, email: string): Promise<string | null> => {
  const trimmed = email.trim();
  if (!trimmed) return null;

  const { data, error } = await supabase.rpc('find_customer_admin_email_conflict', {
    p_tenant_id: tenantId,
    p_email: trimmed,
  });

  if (error) {
    throw error;
  }

  return data || null;
};

const findCreateConflict = async (
  tenantId: number,
  input: { phone?: string; phone_country_code?: string; group_name?: string },
): Promise<{ phone_group_name: string | null; name_group_name: string | null }> => {
  const { data, error } = await supabase.rpc('find_customer_create_conflict', {
    p_tenant_id: tenantId,
    p_phone: input.phone?.trim() || null,
    p_phone_country_code: input.phone_country_code?.trim() || null,
    p_group_name: input.group_name?.trim() || null,
  });

  if (error) {
    throw error;
  }

  const row = (data ?? {}) as {
    phone_group_name?: string | null;
    name_group_name?: string | null;
  };

  return {
    phone_group_name: row.phone_group_name ?? null,
    name_group_name: row.name_group_name ?? null,
  };
};

const searchCustomersByAdminEmail = async (
  tenantId: number,
  emailQuery: string,
): Promise<CustomerAccount[]> => {
  const trimmed = emailQuery.trim();
  if (!trimmed) return [];

  const rows = await listCustomers(tenantId, trimmed);
  const needle = trimmed.toLowerCase();

  return rows.filter((row) => row.email?.toLowerCase().includes(needle));
};

const getCustomerAccountSummary = async (
  tenantId: number,
  customerGroupId: number,
): Promise<CustomerAccountSummary> => {
  const { data, error } = await supabase.rpc('get_customer_account_summary_for_staff', {
    p_tenant_id: tenantId,
    p_customer_group_id: customerGroupId,
  });

  if (error) throw error;

  const result = data as CustomerAccountSummary;
  if (!result?.success) {
    throw new Error(result?.error || 'Failed to load customer account summary.');
  }

  return {
    ...result,
    open_invoices: result.open_invoices ?? [],
    recent_payments: result.recent_payments ?? [],
    recent_ledger: result.recent_ledger ?? [],
    shop_access: result.shop_access ?? [],
  };
};

export const customerRepository = {
  listCustomers,
  listCustomersPaginated,
  isGroupNameTaken,
  createCustomer,
  updateCustomer,
  findAdminEmailConflict,
  findCreateConflict,
  searchCustomersByAdminEmail,
  listCustomerMembers,
  createCustomerMember,
  updateCustomerMember,
  deleteCustomerMember,
  getCustomerAccountSummary,
  deleteCustomerGroup,
};
