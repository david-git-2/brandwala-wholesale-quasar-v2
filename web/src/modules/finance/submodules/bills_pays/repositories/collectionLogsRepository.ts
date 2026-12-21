import { supabase } from 'src/boot/supabase';
import type {
  CollectionLogCursor,
  CollectionLogDashboardSummary,
  CollectionLogItem,
  CollectionLogPageResponse,
  DailyCollectionLogResponse,
} from '../utils/collectionLogs';

const db = supabase as any;

export const collectionLogsRepository = {
  async list(
    tenantId: number,
    tab: 'today_overdue' | 'uncashed_cheques' | 'all',
    search?: string,
    fromDate?: string | null,
    toDate?: string | null,
    limit = 50,
    cursor?: CollectionLogCursor | null,
  ): Promise<CollectionLogPageResponse> {
    const { data, error } = await db.rpc('rpc_list_collection_logs', {
      p_tenant_id: tenantId,
      p_tab: tab,
      p_search: search?.trim() || null,
      p_from_date: fromDate ?? null,
      p_to_date: toDate ?? null,
      p_limit: limit,
      p_cursor: cursor ?? null,
    });
    if (error) throw error;
    return {
      items: Array.isArray(data?.items) ? (data.items as CollectionLogItem[]) : [],
      has_more: Boolean(data?.has_more),
      next_cursor: (data?.next_cursor as CollectionLogCursor | null) ?? null,
    };
  },

  async dailyLog(
    tenantId: number,
    fromDate: string,
    toDate: string,
  ): Promise<DailyCollectionLogResponse> {
    const { data, error } = await db.rpc('rpc_daily_collection_log', {
      p_tenant_id: tenantId,
      p_from_date: fromDate,
      p_to_date: toDate,
    });
    if (error) throw error;
    return {
      from_date: data?.from_date ?? fromDate,
      to_date: data?.to_date ?? toDate,
      total_collected: Number(data?.total_collected ?? 0),
      items: Array.isArray(data?.items) ? (data.items as CollectionLogItem[]) : [],
    };
  },

  async create(payload: Record<string, unknown>): Promise<CollectionLogItem> {
    const { data, error } = await db.rpc('rpc_create_collection_log', {
      p_payload: payload,
    });
    if (error) throw error;
    return data as CollectionLogItem;
  },

  async update(
    id: number,
    action: 'submit_cheque' | 'bounce_cheque' | 'reschedule' | 'mark_not_fulfilled' | 'cancel' | 'revert_realization' | 'edit',
    payload: Record<string, unknown> = {},
  ): Promise<CollectionLogItem> {
    const { data, error } = await db.rpc('rpc_update_collection_log', {
      p_id: id,
      p_action: action,
      p_payload: payload,
    });
    if (error) throw error;
    return data as CollectionLogItem;
  },

  async realize(payload: Record<string, unknown>): Promise<CollectionLogItem> {
    const { data, error } = await db.rpc('rpc_realize_collection_log', {
      p_payload: payload,
    });
    if (error) throw error;
    return data as CollectionLogItem;
  },

  async dashboardSummary(tenantId: number): Promise<CollectionLogDashboardSummary> {
    const { data, error } = await db.rpc('rpc_collection_log_dashboard_summary', {
      p_tenant_id: tenantId,
    });
    if (error) throw error;
    return {
      as_of_date: String(data?.as_of_date ?? ''),
      overdue: Number(data?.overdue ?? 0),
      yesterday: Number(data?.yesterday ?? 0),
      today: Number(data?.today ?? 0),
      tomorrow: Number(data?.tomorrow ?? 0),
    };
  },
};
