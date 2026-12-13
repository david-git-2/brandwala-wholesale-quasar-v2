export const cashbookQueryKeys = {
  root: ['bills_pays', 'cashbook'] as const,
  entities: (tenantId: number | null, entityType: string, params: Record<string, unknown>) =>
    [...cashbookQueryKeys.root, 'entities', tenantId ?? 0, entityType, params] as const,
  tenantCash: (
    tenantId: number | null,
    booksId: number | null,
    params: { currencyCode?: string | null } = {},
  ) =>
    [...cashbookQueryKeys.root, 'tenant_cash', tenantId ?? 0, booksId ?? 0, params] as const,
  detail: (tenantId: number | null, entityType: string, entityId: number | null) =>
    [...cashbookQueryKeys.root, 'detail', tenantId ?? 0, entityType, entityId ?? 0] as const,
  ledger: (tenantId: number | null, entityType: string, entityId: number | null, params: Record<string, unknown>) =>
    [...cashbookQueryKeys.root, 'ledger', tenantId ?? 0, entityType, entityId ?? 0, params] as const,
  cashbookAccount: (booksTenantId: number | null, entityType: string, entityId: number | null) =>
    [...cashbookQueryKeys.root, 'account', booksTenantId ?? 0, entityType, entityId ?? 0] as const,
  points: (cashbookAccountId: number | null) =>
    [...cashbookQueryKeys.root, 'points', cashbookAccountId ?? 0] as const,
  pointPots: (pointId: number | null) =>
    [...cashbookQueryKeys.root, 'point_pots', pointId ?? 0] as const,
  paymentProfile: (
    tenantId: number | null,
    entityType: string,
    entityId: number | null,
    params: Record<string, unknown>,
  ) =>
    [...cashbookQueryKeys.root, 'payment_profile', tenantId ?? 0, entityType, entityId ?? 0, params] as const,
  profileActivity: (
    tenantId: number | null,
    entityType: string,
    entityId: number | null,
    kind: string,
  ) =>
    [...cashbookQueryKeys.root, 'profile_activity', tenantId ?? 0, entityType, entityId ?? 0, kind] as const,
  profilePayDetail: (tenantId: number | null, paysId: number | null) =>
    [...cashbookQueryKeys.root, 'profile_pay_detail', tenantId ?? 0, paysId ?? 0] as const,
};
