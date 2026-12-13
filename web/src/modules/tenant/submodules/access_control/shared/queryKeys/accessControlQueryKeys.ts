export const accessControlQueryKeys = {
  all: ['accessControl'] as const,

  // Modules tab
  tenantModules: (tenantId: number) => ['accessControl', 'tenantModules', { tenantId }] as const,
  catalogModules: () => ['accessControl', 'catalogModules'] as const,

  // Roles tab
  tenantRoles: (tenantId: number, scope: 'app' | 'shop') =>
    ['accessControl', 'tenantRoles', { tenantId, scope }] as const,

  // People hub (TenantMembersPanel)
  tenantMembers: (tenantId: number) => ['accessControl', 'tenantMembers', { tenantId }] as const,
  investors: () => ['accessControl', 'investors'] as const,
};