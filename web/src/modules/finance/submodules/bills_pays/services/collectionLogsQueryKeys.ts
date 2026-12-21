export const collectionLogsQueryKeys = {
  root: ['collection-logs'] as const,
  list: (tenantId: number, tab: string, search: string) =>
    ['collection-logs', tenantId, tab, search] as const,
  dailyRoot: ['daily-collection-log'] as const,
  daily: (tenantId: number, fromDate: string, toDate: string) =>
    ['daily-collection-log', tenantId, fromDate, toDate] as const,
};
