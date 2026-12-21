export const collectionLogsQueryKeys = {
  root: ['collection-logs'] as const,
  list: (tenantId: number, tab: string, search: string, fromDate?: string | null, toDate?: string | null) =>
    ['collection-logs', tenantId, tab, search, fromDate ?? null, toDate ?? null] as const,
  dashboardTodayOverdue: (tenantId: number) =>
    ['collection-logs', tenantId, 'dashboard-today-overdue'] as const,
  dailyRoot: ['daily-collection-log'] as const,
  daily: (tenantId: number, fromDate: string, toDate: string) =>
    ['daily-collection-log', tenantId, fromDate, toDate] as const,
};
