import { supabase } from 'src/boot/supabase';

export const accessControlRepository = {
  async fetchTenantModules(tenantId: number) {
    const { data, error } = await supabase
      .from('tenant_modules')
      .select('*')
      .eq('tenant_id', tenantId);
    if (error) throw error;
    return data || [];
  },

  async fetchCatalogModules() {
    const { data, error } = await supabase.from('modules').select('*');
    if (error) throw error;
    return data || [];
  },

  async fetchTenantRoles(tenantId: number, scope: 'app' | 'shop') {
    const { data, error } = await supabase.rpc('list_tenant_roles', {
      p_tenant_id: tenantId,
      p_scope: scope,
    });
    if (error) throw error;
    return data || [];
  },

  async fetchTenantMembers(tenantId: number) {
    const { data, error } = await supabase
      .from('memberships')
      .select('*')
      .eq('tenant_id', tenantId);
    if (error) throw error;
    return data || [];
  },

  async fetchInvestors() {
    const { data, error } = await supabase.from('investors').select('id, name');
    if (error) throw error;
    return data || [];
  },
};