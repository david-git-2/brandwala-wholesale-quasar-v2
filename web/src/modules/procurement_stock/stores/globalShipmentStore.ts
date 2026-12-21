import { defineStore } from 'pinia';
import { supabase } from 'src/boot/supabase';
import {
  globalShipmentRepository,
  mergeShipmentApFxSnapshot,
  type FinalizeShipmentResult,
  type FinalizeShipmentStockRow,
  type GlobalShipment,
  type GlobalShipmentItem,
  type ShipmentItemOutcome,
  type ShipmentProgressFlow,
  type ShipmentProgressFlowStage,
  type ShipmentProgressTag,
  type ShipmentOutcomeVendorCredit,
  type ShipmentSummaryKPIs,
  type UpdateShipmentDatesInput,
} from '../repositories/globalShipmentRepository';
import type { BatchCodeItem, BatchCodeList } from '../repositories/batchCodeRepository';
import { globalShipmentBoxRepository } from '../repositories/globalShipmentBoxRepository';
import { type GlobalShipmentBox } from '../repositories/globalShipmentBoxRepository';
import {
  globalShipmentCostEntryRepository,
  SHIPMENT_COST_ENTRIES_RETIRED_MESSAGE,
} from '../repositories/globalShipmentCostEntryRepository';
import {
  parseShipmentApIssueParties,
  type ShipmentApIssueParties,
} from '../types/shipmentApIssueParties';
import { globalShipmentLocalCostRepository } from '../repositories/globalShipmentLocalCostRepository';
import {
  fetchShipmentMoneyKernelBundle,
  parseShipmentApBillRows,
  syncShipmentApBills,
} from '../repositories/shipmentMoneyKernelRepository';
import type { ShipmentApBillRow, ShipmentApFxSnapshot } from '../repositories/shipmentApBillsRepository';
import type { GlobalShipmentLocalCost } from '../types/shipmentLocalCost';
import { shipmentSectionRepository } from '../repositories/shipmentSectionRepository';
import {
  LOCAL_COST_BUCKET,
  type CostEntryDraft,
  type GlobalShipmentCostEntry,
  type UpsertShipmentCostEntryPayload,
} from '../types/shipmentCostEntry';
import type { SaveShipmentCostEntriesOptions } from '../repositories/globalShipmentCostEntryRepository';
import { mergeShipmentApBillIntoList } from '../utils/shipmentCostEntryApIssueCache';
import {
  shipmentApBillV2Repository,
  type CreateShipmentApBillPayload,
} from '../repositories/shipmentApBillV2Repository';
import type { ShipmentApKind } from '../constants/shipmentApBuckets';
import type { ShipmentMoneyKernelBundle } from '../repositories/shipmentMoneyKernelRepository';
import type {
  CreateShipmentSectionPayload,
  ShipmentSection,
  UpdateShipmentSectionPayload,
} from '../types/shipmentSection';
import { isShipmentCostsLocked } from '../utils/costEntriesCosting';
import { invalidateSharedShipmentItemsCostingCache, seedSharedShipmentItemsCostingCache } from 'src/modules/procurement_stock/submodules/global_stock/composables/useShipmentItemsCostingCache';
import { applyShipmentWeightBalance } from '../utils/applyShipmentWeightBalance';
import { applyShipmentPurchaseBalance } from '../utils/applyShipmentPurchaseBalance';
import { useVendorStore } from 'src/modules/people/submodules/vendor/stores/vendorStore';
import { useCargoCompanyStore } from './cargoCompanyStore';
import { shouldSyncShipmentApBills } from '../utils/shipmentUpdateApSync';

const COST_AFFECTING_ITEM_FIELDS = new Set([
  'product_weight',
  'package_weight',
  'purchase_price',
  'ordered_quantity',
]);

const COST_AFFECTING_SHIPMENT_FIELDS = new Set(['received_weight', 'total_weight_kg']);

const localCostsFromCostEntries = (
  entries: GlobalShipmentCostEntry[],
  tenantId: number,
): GlobalShipmentLocalCost[] =>
  entries
    .filter((e) => e.cost_bucket === LOCAL_COST_BUCKET && !e.is_capitalizable)
    .map((entry) => {
      const meta = (entry.metadata ?? {}) as { description?: string };
      return {
        id: entry.id,
        tenant_id: entry.tenant_id ?? tenantId,
        shipment_id: entry.shipment_id,
        section_id: entry.section_id ?? null,
        description: entry.description?.trim() || meta.description?.trim() || '',
        amount: Number(entry.amount),
        currency_id: entry.currency_id ?? null,
        created_at: entry.created_at ?? '',
        updated_at: entry.updated_at ?? '',
      };
    });

const reloadShipmentLineCosts = async (shipmentId: number): Promise<GlobalShipmentItem[]> => {
  invalidateSharedShipmentItemsCostingCache(shipmentId);
  return globalShipmentRepository.listShipmentItems(shipmentId);
};

const apFxHasPayments = (apFx: ShipmentApFxSnapshot | null): boolean =>
  (apFx?.material?.payment_count ?? 0) + (apFx?.freight?.payment_count ?? 0) > 0;

const apFxRatesEqual = (
  a: ShipmentApFxSnapshot | null,
  b: ShipmentApFxSnapshot | null,
): boolean => {
  if (!a || !b) return a === b;
  return (
    a.product_conversion_rate === b.product_conversion_rate
    && a.cargo_conversion_rate === b.cargo_conversion_rate
    && a.cargo_rate === b.cargo_rate
    && a.transaction_rate === b.transaction_rate
  );
};

const draftToUpsertPayload = (
  shipmentId: number,
  d: CostEntryDraft,
  defaultCurrencyId: number | null | undefined,
): UpsertShipmentCostEntryPayload => {
  const meta: Record<string, unknown> = {};
  if (d.cost_bucket === 'freight' && d.per_kg_rate != null) {
    meta.per_kg_rate = d.per_kg_rate;
  }
  if (d.note != null && d.note.trim() !== '') {
    meta.note = d.note.trim();
  }

  return {
    shipment_id: shipmentId,
    id: d.id,
    cost_bucket: d.cost_bucket,
    cost_component: d.cost_component,
    is_capitalizable: d.is_capitalizable ?? true,
    description: d.description ?? null,
    amount: Number(d.amount) || 0,
    currency_id: defaultCurrencyId ?? null,
    section_id: d.section_id ?? null,
    metadata: meta as UpsertShipmentCostEntryPayload['metadata'],
  };
};

const payloadTouchesCostFields = (
  payload: Record<string, unknown>,
  fields: Set<string>,
): boolean => Object.keys(payload).some((key) => fields.has(key));

export const useGlobalShipmentStore = defineStore('global_shipment', {
  state: () => ({
    rows: [] as GlobalShipment[],
    loading: false,
    saving: false,
    error: null as string | null,
    pageSize: 10,
    nextCursor: null as number | null,
    hasMore: false,
    search: '',
    statusFilter: null as string | null,
    isArchivedFilter: false,

    // Archived shipment list cache
    archivedRows: [] as GlobalShipment[],
    archivedLoading: false,
    archivedTotal: 0,

    // Single shipment states
    currentShipment: null as GlobalShipment | null,
    currentShipmentSections: [] as ShipmentSection[],
    currentShipmentItems: [] as GlobalShipmentItem[],
    orderedOutcomeSeedsByItemId: {} as Record<number, ShipmentItemOutcome>,
    currentShipmentBoxes: [] as GlobalShipmentBox[],
    currentShipmentStocks: [] as any[],
    currentCostEntries: [] as GlobalShipmentCostEntry[],
    currentShipmentItemOutcomes: [] as ShipmentItemOutcome[],
    currentShipmentVendorCredits: [] as ShipmentOutcomeVendorCredit[],
    currentBatchCodeList: null as BatchCodeList | null,
    currentBatchCodeItems: [] as BatchCodeItem[],
    workspaceHydratedShipmentId: null as number | null,
    currentLocalCosts: [] as GlobalShipmentLocalCost[],
    currentShipmentSummary: null as ShipmentSummaryKPIs | null,
    costEntriesLoading: false,
    settingsFinanceLoading: false,
    settingsFinanceCachedShipmentId: null as number | null,
    settingsFinanceCachedApBills: [] as ShipmentApBillRow[],
    settingsFinanceCachedApFx: null as ShipmentApFxSnapshot | null,
    settingsFinanceCachedCostEntries: [] as GlobalShipmentCostEntry[],
    settingsFinanceCachedApIssueParties: null as ShipmentApIssueParties | null,
    /** True after `get_shipment_money_kernel_bundle` succeeded (not overview preload). */
    settingsFinanceKernelBundleLoaded: false,
    /** Bumped after `sync_shipment_ap_bills` so settings drawer can refresh AP bill chips. */
    shipmentApBillsSyncGeneration: 0,
    costEntriesSaving: false,
    localCostsLoading: false,
    localCostsSaving: false,
    progressTags: [] as ShipmentProgressTag[],
    progressFlows: [] as ShipmentProgressFlow[],
    progressStagesByFlow: {} as Record<number, ShipmentProgressFlowStage[]>,
    progressUpdating: false,
  }),


  actions: {
    async fetchShipments(
      tenantId: number,
      options?: {
        pageSize?: number;
        cursor?: number | null;
        search?: string | null;
        status?: string | null;
        vendorId?: number | null;
        cargoCompanyId?: number | null;
        isArchived?: boolean;
        append?: boolean;
        useWorkspace?: boolean;
      },
    ) {
      this.loading = true;
      this.error = null;
      try {
        const pageSize = options?.pageSize ?? this.pageSize;
        const search = options?.search !== undefined ? options.search : this.search;
        const status = options?.status !== undefined ? options.status : this.statusFilter;
        const isArchived = options?.isArchived !== undefined ? options.isArchived : this.isArchivedFilter;
        const vendorId = options?.vendorId ?? null;
        const cargoCompanyId = options?.cargoCompanyId ?? null;
        const cursor = options?.append ? (options.cursor ?? this.nextCursor) : null;
        const useWorkspace = options?.useWorkspace !== false;

        const result = useWorkspace
          ? await globalShipmentRepository.listInboundShipmentsWorkspace(
              tenantId,
              pageSize,
              cursor,
              search || undefined,
              status || undefined,
              isArchived,
              vendorId,
              cargoCompanyId,
              !options?.append,
            )
          : await globalShipmentRepository.listPaginated(
              tenantId,
              pageSize,
              cursor,
              search || undefined,
              status || undefined,
              isArchived,
              vendorId,
              cargoCompanyId,
            );

        if (
          useWorkspace &&
          'vendors' in result &&
          Array.isArray(result.vendors) &&
          result.vendors.length > 0
        ) {
          const vendorStore = useVendorStore();
          vendorStore.items = result.vendors.map((v) => ({
            id: v.id,
            name: v.name,
            code: v.code,
            market_code: v.market_code,
            tenant_id: v.tenant_id,
            is_default: v.is_default,
            email: null,
            phone: null,
            address: null,
            website: null,
          }));
        }
        if (
          useWorkspace &&
          'cargoCompanies' in result &&
          Array.isArray(result.cargoCompanies) &&
          result.cargoCompanies.length > 0
        ) {
          const cargoCompanyStore = useCargoCompanyStore();
          cargoCompanyStore.seedFromListReference(tenantId, result.cargoCompanies);
        }

        if (options?.append) {
          this.rows = [...this.rows, ...result.data];
        } else {
          this.rows = result.data;
        }
        this.pageSize = result.meta.pageSize;
        this.nextCursor = result.meta.nextCursor;
        this.hasMore = result.meta.hasMore;
        if (result.meta.archivedTotal !== undefined) {
          this.archivedTotal = result.meta.archivedTotal;
        }
        this.search = search || '';
        this.statusFilter = status;
        this.isArchivedFilter = isArchived;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to load shipments';
      } finally {
        this.loading = false;
      }
    },

    async fetchArchivedShipments(tenantId: number, search?: string) {
      this.archivedLoading = true;
      try {
        const allArchived: GlobalShipment[] = [];
        let cursor: number | null = null;
        let hasMore = true;
        let archivedBadgeTotal = 0;
        while (hasMore) {
          const result = await globalShipmentRepository.listPaginated(
            tenantId,
            100,
            cursor,
            search || undefined,
            undefined,
            true,
          );
          if (cursor === null && result.meta.archivedTotal !== undefined) {
            archivedBadgeTotal = result.meta.archivedTotal;
          }
          allArchived.push(...result.data);
          hasMore = result.meta.hasMore;
          cursor = result.meta.nextCursor;
          if (result.data.length === 0) break;
        }
        this.archivedRows = allArchived;
        this.archivedTotal = archivedBadgeTotal;
        return allArchived;
      } catch (err: unknown) {
        console.error('Failed to load archived shipments', err);
        return [];
      } finally {
        this.archivedLoading = false;
      }
    },

    async fetchShipmentBoxes(shipmentId: number) {
      try {
        const boxes = await globalShipmentBoxRepository.listByShipmentId(shipmentId);
        this.currentShipmentBoxes = boxes;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to load boxes';
      }
    },

    async fetchShipmentSections(shipmentId: number) {
      try {
        const sections = await shipmentSectionRepository.listByShipmentId(shipmentId);
        this.currentShipmentSections = sections;
        return sections;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to load shipment sections';
        return [];
      }
    },

    async fetchShipmentDetails(
      shipmentId: number,
      options?: { force?: boolean; skipIfHydrated?: boolean },
    ) {
      if (
        !options?.force &&
        options?.skipIfHydrated &&
        this.workspaceHydratedShipmentId === shipmentId &&
        this.currentShipment?.id === shipmentId
      ) {
        return;
      }
      this.loading = true;
      this.error = null;
      try {
        const overview = await globalShipmentRepository.getShipmentOverviewDetails(shipmentId);
        this.currentShipment = overview.shipment;
        this.currentShipmentItems = overview.items;
        this.currentShipmentBoxes = overview.boxes;
        this.currentShipmentSections = overview.sections;
        this.currentCostEntries = overview.cost_entries as any;
        this.settingsFinanceCachedCostEntries = overview.cost_entries as GlobalShipmentCostEntry[];
        this.currentShipmentItemOutcomes = overview.item_outcomes;
        this.currentShipmentVendorCredits = overview.outcome_vendor_credits;
        this.currentBatchCodeList = overview.batch_code_list;
        this.currentBatchCodeItems = overview.batch_code_items;
        this.workspaceHydratedShipmentId = shipmentId;
        this.currentLocalCosts = localCostsFromCostEntries(
          overview.cost_entries,
          overview.shipment.tenant_id,
        );

        if (overview.shipment.progress_flow_id && overview.flow_stages?.length) {
          this.progressStagesByFlow[overview.shipment.progress_flow_id] = overview.flow_stages;
          this.progressTags = overview.flow_stages.map((stage) => ({
            id: stage.tag_id,
            name: stage.name,
            slug: stage.slug,
            group_name: 'shipment_progress',
            sort_order: stage.sort_order,
            color: stage.color,
            is_active: stage.is_active,
          }));
        }

        this.currentShipmentStocks = [];

        const prevApFx =
          this.settingsFinanceCachedShipmentId === shipmentId
            ? this.settingsFinanceCachedApFx
            : null;
        this.settingsFinanceCachedShipmentId = shipmentId;
        this.settingsFinanceKernelBundleLoaded = false;
        this.settingsFinanceCachedApFx = overview.ap_fx;
        void this.maybeRestampLandedCostsAfterApFx(shipmentId, overview.ap_fx, prevApFx);
        if (overview.ap_bills != null) {
          this.settingsFinanceCachedApBills = parseShipmentApBillRows(overview.ap_bills);
        }
        this.settingsFinanceCachedApIssueParties = parseShipmentApIssueParties(
          overview.ap_issue_parties,
        );

        void this.loadSettingsFinanceBundle(shipmentId, {
          force: Boolean(options?.force),
          contextTenantId: overview.shipment.tenant_id,
        }).catch((err: unknown) => {
          console.warn('preload shipment finance bundle failed', err);
        });

        return overview;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to load shipment details';
      } finally {
        this.loading = false;
      }
    },


    async fetchShipmentSummary(shipmentId: number) {
      try {
        const preload =
          this.currentShipment && this.currentShipment.id === shipmentId
            ? {
                shipment: this.currentShipment,
                items: this.currentShipmentItems,
                cost_entries: this.currentCostEntries,
                boxes: this.currentShipmentBoxes,
                apFx: this.settingsFinanceCachedApFx,
              }
            : undefined;
        this.currentShipmentSummary = await globalShipmentRepository.getShipmentSummary(
          shipmentId,
          preload as Parameters<typeof globalShipmentRepository.getShipmentSummary>[1],
        );
        return this.currentShipmentSummary;
      } catch (err: unknown) {
        console.error('Failed to fetch shipment summary', err);
        return null;
      }
    },

    async fetchCostEntries(shipmentId: number) {
      this.costEntriesLoading = true;
      try {
        this.currentCostEntries = [];
        if (this.settingsFinanceCachedShipmentId === shipmentId) {
          this.settingsFinanceCachedCostEntries = [];
        }
        return this.currentCostEntries;
      } finally {
        this.costEntriesLoading = false;
      }
    },

    async loadSettingsFinanceBundle(
      shipmentId: number,
      options?: { force?: boolean; contextTenantId?: number | null },
    ): Promise<{
      apBills: ShipmentApBillRow[];
      apFx: ShipmentApFxSnapshot | null;
      apIssueParties: ShipmentApIssueParties | null;
    }> {
      if (
        !options?.force &&
        this.settingsFinanceCachedShipmentId === shipmentId &&
        this.settingsFinanceKernelBundleLoaded
      ) {
        this.currentCostEntries = this.settingsFinanceCachedCostEntries as GlobalShipmentCostEntry[];
        return {
          apBills: this.settingsFinanceCachedApBills,
          apFx: this.settingsFinanceCachedApFx,
          apIssueParties: this.settingsFinanceCachedApIssueParties,
        };
      }
      this.settingsFinanceLoading = true;
      this.costEntriesLoading = true;
      try {
        const contextTenantId =
          options?.contextTenantId ??
          (this.currentShipment?.id === shipmentId ? this.currentShipment.tenant_id : null);
        const prevApFx = this.settingsFinanceCachedApFx;
        const bundle = await fetchShipmentMoneyKernelBundle(shipmentId, contextTenantId);
        this.currentCostEntries = bundle.costEntries as GlobalShipmentCostEntry[];
        this.settingsFinanceCachedShipmentId = shipmentId;
        this.settingsFinanceCachedApBills = bundle.apBills;
        this.settingsFinanceCachedApFx = bundle.apFx;
        this.settingsFinanceCachedCostEntries = bundle.costEntries as GlobalShipmentCostEntry[];
        this.settingsFinanceCachedApIssueParties = bundle.apIssueParties;
        this.settingsFinanceKernelBundleLoaded = true;
        if (this.currentShipment?.id === shipmentId) {
          this.currentShipment = mergeShipmentApFxSnapshot(this.currentShipment, bundle.apFx);
        }
        void this.maybeRestampLandedCostsAfterApFx(shipmentId, bundle.apFx, prevApFx);
        return {
          apBills: bundle.apBills,
          apFx: bundle.apFx,
          apIssueParties: bundle.apIssueParties,
        };
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to load shipment finance';
        throw err;
      } finally {
        this.settingsFinanceLoading = false;
        this.costEntriesLoading = false;
      }
    },

    async fetchLocalCosts(shipmentId: number) {
      this.localCostsLoading = true;
      try {
        if (
          this.currentShipment?.id === shipmentId &&
          this.currentCostEntries.length > 0
        ) {
          this.currentLocalCosts = localCostsFromCostEntries(
            this.currentCostEntries,
            this.currentShipment.tenant_id,
          );
          return this.currentLocalCosts;
        }
        this.currentLocalCosts = await globalShipmentLocalCostRepository.listByShipmentId(shipmentId);
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to load local costs';
        this.currentLocalCosts = [];
        throw err;
      } finally {
        this.localCostsLoading = false;
      }
    },

    async syncShipmentApBillsQuiet(shipmentId: number) {
      try {
        await syncShipmentApBills(shipmentId);
        if (this.currentShipment?.id === shipmentId) {
          this.shipmentApBillsSyncGeneration += 1;
        }
        this.settingsFinanceCachedShipmentId = null;
        this.settingsFinanceCachedApIssueParties = null;
      } catch (err: unknown) {
        console.warn('sync_shipment_ap_bills failed', err);
      }
    },

    async saveShipmentLocalCost(
      shipmentId: number,
      payload: {
        id?: number | null;
        description: string;
        amount: number;
        section_id?: number | null;
        currency_id?: number | null;
      },
    ) {
      const shipment = this.currentShipment;
      if (!shipment || shipment.id !== shipmentId) {
        throw new Error('Shipment not loaded');
      }
      if (shipment.status === 'cancelled' || shipment.is_closed === true) {
        throw new Error('Shipment is read-only');
      }

      this.localCostsSaving = true;
      this.error = null;
      try {
        const trimmed = payload.description.trim();
        if (!trimmed) throw new Error('Description is required');
        if (payload.amount < 0) throw new Error('Amount must be ≥ 0');

        let saved: GlobalShipmentLocalCost;
        if (payload.id) {
          saved = await globalShipmentLocalCostRepository.update(payload.id, {
            description: trimmed,
            amount: payload.amount,
            section_id: payload.section_id ?? null,
            currency_id: payload.currency_id ?? null,
          });
          const idx = this.currentLocalCosts.findIndex((r) => r.id === saved.id);
          if (idx >= 0) this.currentLocalCosts[idx] = saved;
          else this.currentLocalCosts.push(saved);
        } else {
          saved = await globalShipmentLocalCostRepository.create({
            tenant_id: shipment.tenant_id,
            shipment_id: shipmentId,
            description: trimmed,
            amount: payload.amount,
            section_id: payload.section_id ?? null,
            currency_id: payload.currency_id ?? null,
          });
          this.currentLocalCosts.push(saved);
        }
        await this.syncShipmentApBillsQuiet(shipmentId);
        return saved;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to save local cost';
        throw err;
      } finally {
        this.localCostsSaving = false;
      }
    },

    async deleteShipmentLocalCost(id: number) {
      const shipment = this.currentShipment;
      if (shipment?.status === 'cancelled' || shipment?.is_closed === true) {
        throw new Error('Shipment is read-only');
      }
      this.localCostsSaving = true;
      this.error = null;
      try {
        await globalShipmentLocalCostRepository.remove(id);
        this.currentLocalCosts = this.currentLocalCosts.filter((r) => r.id !== id);
        if (shipment?.id) {
          await this.syncShipmentApBillsQuiet(shipment.id);
        }
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to delete local cost';
        throw err;
      } finally {
        this.localCostsSaving = false;
      }
    },

    /**
     * Upsert/delete cost entries in one RPC. Server re-stamps landed_cost_bdt once.
     */
    async saveCostEntries(
      shipmentId: number,
      drafts: CostEntryDraft[],
      options?: Pick<SaveShipmentCostEntriesOptions, 'receivedWeight' | 'totalWeightKg'>,
    ) {
      const shipment = this.currentShipment;
      if (!shipment || shipment.id !== shipmentId) {
        throw new Error('Shipment not loaded');
      }

      if (isShipmentCostsLocked(shipment)) {
        throw new Error('Shipment costs are locked');
      }

      const existingIds = new Set(this.currentCostEntries.map((e: any) => e.id));
      const keptIds = new Set(
        drafts.map((d) => d.id).filter((id): id is number => typeof id === 'number'),
      );
      const deleteIds = [...existingIds].filter(
        (id): id is number => typeof id === 'number' && !keptIds.has(id),
      );
      const entries = drafts.map((d) =>
        draftToUpsertPayload(shipmentId, d, shipment.shipment_purchase_currency_id),
      );

      return this.saveCostEntriesBatch(shipmentId, entries, {
        deleteIds,
        receivedWeight: options?.receivedWeight,
        totalWeightKg: options?.totalWeightKg,
      });
    },

    async saveCostEntriesBatch(
      shipmentId: number,
      entries: UpsertShipmentCostEntryPayload[],
      options: SaveShipmentCostEntriesOptions = {},
    ) {
      const shipment = this.currentShipment;
      if (!shipment || shipment.id !== shipmentId) {
        throw new Error('Shipment not loaded');
      }

      const weightOnly =
        entries.length === 0 &&
        (options.receivedWeight != null || options.totalWeightKg != null);
      if (weightOnly) {
        const next =
          options.totalWeightKg ?? options.receivedWeight ?? null;
        return this.updateShipment(shipmentId, {
          received_weight: next,
          total_weight_kg: next,
        });
      }

      throw new Error(SHIPMENT_COST_ENTRIES_RETIRED_MESSAGE);
    },

    kernelApBillRowFromRpc(
      shipmentId: number,
      bucket: ShipmentApKind,
      result: Record<string, unknown>,
      statusOverride?: string,
      section?: { section_id?: number | null; section_title?: string | null },
    ): ShipmentApBillRow {
      const total = Number(result.total_amount);
      const due = Number(result.due_amount);
      const resultMeta =
        result.meta && typeof result.meta === 'object'
          ? (result.meta as Record<string, unknown>)
          : {};
      const sectionIdRaw = section?.section_id ?? resultMeta.section_id;
      const sectionId =
        sectionIdRaw != null && Number.isFinite(Number(sectionIdRaw))
          ? Number(sectionIdRaw)
          : null;
      const sectionTitleRaw =
        section?.section_title ?? resultMeta.section_title;
      const sectionTitle =
        typeof sectionTitleRaw === 'string' && sectionTitleRaw.trim() !== ''
          ? sectionTitleRaw.trim()
          : null;
      return {
        id: Number(result.bill_id),
        invoice_no: String(result.invoice_no ?? ''),
        invoice_date:
          typeof result.invoice_date === 'string' && result.invoice_date.trim() !== ''
            ? String(result.invoice_date).slice(0, 10)
            : null,
        ap_kind: bucket,
        ap_shipment_id: shipmentId,
        source_type: 'shipment_cost',
        source_id: String(shipmentId),
        source_key: String(result.source_key ?? `${bucket}`),
        invoice_status: String(statusOverride ?? result.status ?? 'draft'),
        payment_status: null,
        total_amount: Number.isFinite(total) ? total : 0,
        due_amount: Number.isFinite(due) ? due : 0,
        section_id: sectionId,
        section_title: sectionTitle,
      };
    },

    async createShipmentApBillV2(
      shipmentId: number,
      bucket: ShipmentApKind,
      payload: CreateShipmentApBillPayload,
    ) {
      const shipment = this.currentShipment;
      if (!shipment || shipment.id !== shipmentId) throw new Error('Shipment not loaded');
      this.costEntriesSaving = true;
      try {
        const result = await shipmentApBillV2Repository.create(shipmentId, bucket, payload);
        const row = this.kernelApBillRowFromRpc(shipmentId, bucket, result, undefined, {
          section_id: payload.meta.section_id,
          section_title: payload.meta.section_title ?? null,
        });
        if (payload.invoice_date) row.invoice_date = payload.invoice_date.slice(0, 10);
        const rpcLines = result.cost_lines;
        if (Array.isArray(rpcLines) && rpcLines.length > 0) {
          row.cost_lines = (rpcLines as Record<string, unknown>[]).map((l) => ({
            cost_component: String(l.cost_component ?? 'misc'),
            amount: Number(l.amount) || 0,
            description: (l.description as string | null) ?? null,
          }));
        } else {
          row.cost_lines = payload.lines
            .filter((l) => Number(l.amount) > 0)
            .map((l) => ({
              cost_component: l.cost_component,
              amount: Number(l.amount),
              description: l.description ?? null,
            }));
        }
        if (this.settingsFinanceCachedShipmentId === shipmentId) {
          this.settingsFinanceCachedApBills = mergeShipmentApBillIntoList(
            this.settingsFinanceCachedApBills,
            row,
          );
        }
        return result;
      } finally {
        this.costEntriesSaving = false;
      }
    },

    async updateShipmentApBillV2(
      shipmentId: number,
      billId: number,
      payload: Partial<CreateShipmentApBillPayload>,
    ) {
      const shipment = this.currentShipment;
      if (!shipment || shipment.id !== shipmentId) throw new Error('Shipment not loaded');
      this.costEntriesSaving = true;
      try {
        const result = await shipmentApBillV2Repository.update(shipmentId, billId, payload);
        const existing = this.settingsFinanceCachedApBills.find((b) => b.id === billId);
        const bucket = (existing?.ap_kind ?? 'material') as ShipmentApKind;
        const row = this.kernelApBillRowFromRpc(shipmentId, bucket, result, undefined, {
          section_id: payload.meta?.section_id ?? existing?.section_id ?? null,
          section_title:
            payload.meta?.section_title ?? existing?.section_title ?? null,
        });
        if (payload.invoice_date) row.invoice_date = payload.invoice_date.slice(0, 10);
        else if (existing?.invoice_date) row.invoice_date = existing.invoice_date;
        const rpcLines = result.cost_lines;
        if (Array.isArray(rpcLines) && rpcLines.length > 0) {
          row.cost_lines = (rpcLines as Record<string, unknown>[]).map((l) => ({
            cost_component: String(l.cost_component ?? 'misc'),
            amount: Number(l.amount) || 0,
            description: (l.description as string | null) ?? null,
          }));
        } else if (payload.lines?.length) {
          row.cost_lines = payload.lines
            .filter((l) => Number(l.amount) > 0)
            .map((l) => ({
              cost_component: l.cost_component,
              amount: Number(l.amount),
              description: l.description ?? null,
            }));
        }
        if (this.settingsFinanceCachedShipmentId === shipmentId) {
          this.settingsFinanceCachedApBills = mergeShipmentApBillIntoList(
            this.settingsFinanceCachedApBills,
            row,
          );
        }
        return result;
      } finally {
        this.costEntriesSaving = false;
      }
    },

    async voidShipmentApBillV2(shipmentId: number, billId: number) {
      await shipmentApBillV2Repository.voidDraft(shipmentId, billId);
      if (this.settingsFinanceCachedShipmentId === shipmentId) {
        this.settingsFinanceCachedApBills = this.settingsFinanceCachedApBills.filter(
          (b) => b.id !== billId,
        );
      }
    },

    applySettingsFinanceBundle(shipmentId: number, bundle: ShipmentMoneyKernelBundle) {
      const prevApFx = this.settingsFinanceCachedApFx;
      this.settingsFinanceCachedShipmentId = shipmentId;
      this.settingsFinanceCachedApBills = bundle.apBills;
      this.settingsFinanceCachedApFx = bundle.apFx;
      this.settingsFinanceCachedApIssueParties = bundle.apIssueParties;
      if (bundle.costEntries.length > 0) {
        this.currentCostEntries = bundle.costEntries as GlobalShipmentCostEntry[];
        this.settingsFinanceCachedCostEntries = bundle.costEntries as GlobalShipmentCostEntry[];
      }
      if (this.currentShipment?.id === shipmentId) {
        this.currentShipment = mergeShipmentApFxSnapshot(this.currentShipment, bundle.apFx);
      }
      void this.maybeRestampLandedCostsAfterApFx(shipmentId, bundle.apFx, prevApFx);
    },

    async maybeRestampLandedCostsAfterApFx(
      shipmentId: number,
      apFx: ShipmentApFxSnapshot | null,
      previousApFx: ShipmentApFxSnapshot | null,
    ) {
      if (!apFx || !apFxHasPayments(apFx)) return;
      if (apFxRatesEqual(apFx, previousApFx)) return;
      const shipment = this.currentShipment;
      if (!shipment || shipment.id !== shipmentId) return;
      if (isShipmentCostsLocked(shipment)) return;
      try {
        await globalShipmentRepository.stampShipmentLandedCosts(shipmentId);
        this.currentShipmentItems = await reloadShipmentLineCosts(shipmentId);
      } catch (err: unknown) {
        console.warn('stamp landed costs after ap fx failed', err);
      }
    },

    async issueShipmentApBillDraft(shipmentId: number, billId: number) {
      const shipment = this.currentShipment;
      if (!shipment || shipment.id !== shipmentId) throw new Error('Shipment not loaded');
      const bundle = await shipmentApBillV2Repository.issue(shipmentId, billId);
      this.applySettingsFinanceBundle(shipmentId, bundle);
      return bundle;
    },

    async issueCostEntryInvoice(shipmentId: number, _costEntryId: number) {
      const shipment = this.currentShipment;
      if (!shipment || shipment.id !== shipmentId) {
        throw new Error('Shipment not loaded');
      }
      throw new Error(SHIPMENT_COST_ENTRIES_RETIRED_MESSAGE);
    },

    async lockShipmentCosts(shipmentId: number) {
      this.saving = true;
      this.error = null;
      try {
        const updated = await globalShipmentRepository.lockShipmentCosts(shipmentId);
        if (this.currentShipment?.id === shipmentId) {
          this.currentShipment = { ...this.currentShipment, ...updated };
        }
        return updated;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to lock shipment costs';
        throw err;
      } finally {
        this.saving = false;
      }
    },

    /**
     * Match invoices: write paid purchase total to the single product cost entry.
     * Multiple product FX rows → edit on Landed cost instead.
     */
    async savePurchaseInvoiceTotal(shipmentId: number, total: number) {
      const shipment = this.currentShipment;
      if (!shipment || shipment.id !== shipmentId) {
        throw new Error('Current shipment not loaded');
      }

      const count = this.currentCostEntries.filter((e: any) => e.cost_bucket === 'material').length;
      if (count > 1) {
        throw new Error(
          'Multiple product cost entries exist. Update on Landed cost tab directly.',
        );
      }

      this.costEntriesSaving = true;
      this.error = null;
      try {
        const existing: any = this.currentCostEntries.find((e: any) => e.cost_bucket === 'material');
        const rounded = Math.round(total * 100) / 100;
        const payload: UpsertShipmentCostEntryPayload = {
          shipment_id: shipmentId,
          id: existing?.id ?? null,
          cost_bucket: 'material',
          cost_component: 'subtotal',
          amount: rounded,
          currency_id: existing?.currency_id ?? shipment.shipment_purchase_currency_id,
          metadata: existing?.metadata ?? {},
        };
        await globalShipmentCostEntryRepository.upsert(payload);

        this.currentCostEntries =
          (await globalShipmentCostEntryRepository.listByShipmentId(shipmentId)) as any;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to save purchase invoice total';
        throw err;
      } finally {
        this.costEntriesSaving = false;
      }
    },

    async applyWeightBalance(shipmentId: number) {
      this.loading = true;
      this.error = null;
      try {
        const preload =
          this.currentShipment && this.currentShipment.id === shipmentId
            ? { shipment: this.currentShipment, items: this.currentShipmentItems }
            : undefined;
        const result = await applyShipmentWeightBalance(shipmentId, preload);
        await this.fetchShipmentDetails(shipmentId);
        return result;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to apply weight balance';
        throw err;
      } finally {
        this.loading = false;
      }
    },

    async applyPurchaseBalance(shipmentId: number) {
      this.loading = true;
      this.error = null;
      try {
        if (!this.currentCostEntries.length || this.currentShipment?.id !== shipmentId) {
          await this.fetchCostEntries(shipmentId);
        }
        const preload =
          this.currentShipment && this.currentShipment.id === shipmentId
            ? {
                shipment: this.currentShipment,
                items: this.currentShipmentItems,
                costEntries: this.currentCostEntries,
              }
            : undefined;
        const result = await applyShipmentPurchaseBalance(shipmentId, preload as any);
        await this.fetchShipmentDetails(shipmentId);
        return result;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to apply purchase balance';
        throw err;
      } finally {
        this.loading = false;
      }
    },

    async createShipment(
      tenantId: number,
      payload: {
        name: string;
        type: 'international' | 'local' | 'transfer';
        shipment_purchase_currency_id: number | null;
        shipment_cost_currency_id: number | null;
      },
    ) {
      this.loading = true;
      this.error = null;
      try {
        const newShipment = await globalShipmentRepository.createShipment(tenantId, payload);
        this.rows.unshift(newShipment);
        return newShipment;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to create shipment';
        throw err;
      } finally {
        this.loading = false;
      }
    },

    async createShipmentDraft(
      tenantId: number,
      payload: {
        name: string;
        type: 'international' | 'local' | 'transfer';
        vendor_id?: number | null;
        cargo_company_id?: number | null;
      },
    ) {
      this.loading = true;
      this.error = null;
      try {
        const newShipment = await globalShipmentRepository.createShipmentDraft(tenantId, payload);
        this.rows.unshift(newShipment);
        return newShipment;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to create shipment';
        throw err;
      } finally {
        this.loading = false;
      }
    },

    async updateShipment(
      id: number,
      payload: Partial<
        Omit<GlobalShipment, 'id' | 'created_at' | 'updated_at' | 'tenant_id'>
      >,
    ) {
      this.loading = true;
      this.error = null;
      try {
        const updated = await globalShipmentRepository.updateShipment(id, payload);
        if (this.currentShipment?.id === id) {
          this.currentShipment = updated;
          if (payloadTouchesCostFields(payload as Record<string, unknown>, COST_AFFECTING_SHIPMENT_FIELDS)) {
            this.currentShipmentItems = await reloadShipmentLineCosts(id);
          }
        }
        const index = this.rows.findIndex((r) => r.id === id);
        if (index !== -1) {
          this.rows[index] = updated;
        }
        if (shouldSyncShipmentApBills(payload as Record<string, unknown>)) {
          await this.syncShipmentApBillsQuiet(id);
        }
        return updated;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to update shipment';
        throw err;
      } finally {
        this.loading = false;
      }
    },

    async updateShipmentDates(
      tenantId: number,
      shipmentId: number,
      input: UpdateShipmentDatesInput,
    ) {
      this.error = null;
      try {
        await globalShipmentRepository.updateShipmentDates(tenantId, shipmentId, input);
        await this.fetchShipmentDetails(shipmentId);
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to update shipment dates';
        throw err;
      }
    },

    async archiveShipment(id: number) {
      this.saving = true;
      this.error = null;
      try {
        const archived = await globalShipmentRepository.archiveShipment(id);
        // Remove from active list
        this.rows = this.rows.filter((r) => r.id !== id);
        // Add to archived list if loaded
        if (!this.archivedRows.some((r) => r.id === id)) {
          this.archivedRows.unshift(archived);
          this.archivedTotal++;
        }
        if (this.currentShipment?.id === id) {
          this.currentShipment = archived;
        }
        return archived;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to archive shipment';
        throw err;
      } finally {
        this.saving = false;
      }
    },

    async unarchiveShipment(id: number) {
      this.saving = true;
      this.error = null;
      try {
        const restored = await globalShipmentRepository.unarchiveShipment(id);
        // Remove from archived list
        this.archivedRows = this.archivedRows.filter((r) => r.id !== id);
        this.archivedTotal = Math.max(0, this.archivedTotal - 1);
        // Add to active list if matching filter
        if (!this.rows.some((r) => r.id === id) && !this.isArchivedFilter) {
          this.rows.unshift(restored);
        }
        if (this.currentShipment?.id === id) {
          this.currentShipment = restored;
        }
        return restored;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to unarchive shipment';
        throw err;
      } finally {
        this.saving = false;
      }
    },

    async purgeArchivedShipment(id: number) {
      this.saving = true;
      this.error = null;
      try {
        await globalShipmentRepository.purgeArchivedShipment(id);
        this.archivedRows = this.archivedRows.filter((r) => r.id !== id);
        this.archivedTotal = Math.max(0, this.archivedTotal - 1);
        this.rows = this.rows.filter((r) => r.id !== id);
        if (this.currentShipment?.id === id) {
          this.currentShipment = null;
          this.currentShipmentSections = [];
          this.currentShipmentItems = [];
          this.currentShipmentBoxes = [];
          this.currentShipmentStocks = [];
          this.currentCostEntries = [];
          this.currentLocalCosts = [];
        }
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to permanently delete archived shipment';
        throw err;
      } finally {
        this.saving = false;
      }
    },

    async deleteShipment(id: number) {
      this.loading = true;
      this.error = null;
      try {
        // Block delete if referenced in global_stocks
        const isReferenced = await globalShipmentRepository.checkShipmentStockReferences(id);
        if (isReferenced) {
          throw new Error(
            'Cannot delete shipment. One or more shipment items are currently referenced in Warehouse Stock.',
          );
        }

        await globalShipmentRepository.deleteShipment(id);
        this.rows = this.rows.filter((r) => r.id !== id);
        if (this.currentShipment?.id === id) {
          this.currentShipment = null;
          this.currentShipmentSections = [];
          this.currentShipmentItems = [];
          this.currentShipmentBoxes = [];
          this.currentShipmentStocks = [];
          this.currentCostEntries = [];
          this.currentLocalCosts = [];
        }
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to delete shipment';
        throw err;
      } finally {
        this.loading = false;
      }
    },

    takeOrderedOutcomeSeed(itemId: number): ShipmentItemOutcome | undefined {
      const row = this.orderedOutcomeSeedsByItemId[itemId];
      if (!row) return undefined;
      const next = { ...this.orderedOutcomeSeedsByItemId };
      delete next[itemId];
      this.orderedOutcomeSeedsByItemId = next;
      return row;
    },

    mergeShipmentItems(shipmentId: number, items: GlobalShipmentItem[]) {
      if (this.currentShipment?.id !== shipmentId || items.length === 0) return;
      const itemMap = new Map(this.currentShipmentItems.map((item) => [item.id, item]));
      for (const newItem of items) {
        if (newItem?.id != null) itemMap.set(newItem.id, newItem);
      }
      this.currentShipmentItems = Array.from(itemMap.values()).sort(
        (a, b) => (a.sort_order ?? 0) - (b.sort_order ?? 0),
      );
    },

    async addShipmentItem(
      payload: Omit<GlobalShipmentItem, 'id' | 'created_at' | 'updated_at' | 'sort_order'>,
    ) {
      this.saving = true;
      this.error = null;
      try {
        const maxSortOrder =
          this.currentShipmentItems.length > 0
            ? Math.max(...this.currentShipmentItems.map((item) => item.sort_order ?? 0))
            : 0;
        const defaultSectionId =
          payload.section_id ??
          (this.currentShipment?.id === payload.shipment_id
            ? (this.currentShipmentSections[0]?.id ?? null)
            : null);

        const { item: newItem, orderedOutcome } = await globalShipmentRepository.createShipmentItem({
          ...payload,
          section_id: defaultSectionId,
          sort_order: maxSortOrder + 1,
        });
        if (this.currentShipment?.id === payload.shipment_id) {
          this.currentShipmentItems.push(newItem);
          this.orderedOutcomeSeedsByItemId[newItem.id] = orderedOutcome;
        }
        return newItem;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to add shipment item';
        throw err;
      } finally {
        this.saving = false;
      }
    },

    async addShipmentItemsBulk(
      shipmentId: number,
      items: Omit<GlobalShipmentItem, 'id' | 'created_at' | 'updated_at' | 'sort_order'>[],
    ) {
      if (items.length === 0) return [];
      this.saving = true;
      this.error = null;
      try {
        const addedItems = await globalShipmentRepository.createShipmentItemsBulk(
          shipmentId,
          items as any,
        );
        this.mergeShipmentItems(shipmentId, addedItems);
        return addedItems;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to add shipment items in bulk';
        throw err;
      } finally {
        this.saving = false;
      }
    },

    async updateShipmentItem(
      id: number,
      payload: Partial<
        Omit<GlobalShipmentItem, 'id' | 'created_at' | 'updated_at' | 'shipment_id'>
      >,
    ) {
      const index = this.currentShipmentItems.findIndex((item) => item.id === id);
      if (index === -1) {
        throw new Error('Item not found in current shipment');
      }
      const existingItem = this.currentShipmentItems[index];
      if (!existingItem) {
        throw new Error('Item not found in current shipment');
      }

      // Snapshot previous item state for rollback if API call fails
      const previousItem = { ...existingItem };

      // Optimistically update local store state instantly (0ms delay)
      const optimisticItem = { ...previousItem, ...payload } as GlobalShipmentItem;
      const optimisticItems = [...this.currentShipmentItems];
      optimisticItems[index] = optimisticItem;
      this.currentShipmentItems = optimisticItems;

      this.saving = true;
      this.error = null;

      try {
        const updated = await globalShipmentRepository.updateShipmentItem(id, payload);
        if (this.currentShipment?.id === updated.item.shipment_id) {
          invalidateSharedShipmentItemsCostingCache(updated.item.shipment_id);
          this.currentShipmentItems = updated.items;
          if (updated.orderedOutcome) {
            this.orderedOutcomeSeedsByItemId[id] = updated.orderedOutcome;
          }
        }
        return updated.item;
      } catch (err: unknown) {
        // Rollback optimistic update on error
        const rollbackItems = [...this.currentShipmentItems];
        const rollbackIndex = rollbackItems.findIndex((item) => item.id === id);
        if (rollbackIndex !== -1) {
          rollbackItems[rollbackIndex] = previousItem;
          this.currentShipmentItems = rollbackItems;
        }
        this.error = (err as Error).message || 'Failed to update shipment item';
        throw err;
      } finally {
        this.saving = false;
      }
    },

    async updateShipmentItemsBulk(
      shipmentId: number,
      updates: Array<{
        id: number;
        payload: Partial<
          Omit<GlobalShipmentItem, 'id' | 'created_at' | 'updated_at' | 'shipment_id'>
        >;
      }>,
    ) {
      if (updates.length === 0) return [];
      this.saving = true;
      this.error = null;
      try {
        const updatedItems = await globalShipmentRepository.updateShipmentItemsBulk(
          shipmentId,
          updates,
        );

        if (this.currentShipment?.id === shipmentId) {
          const itemMap = new Map(this.currentShipmentItems.map((item) => [item.id, item]));
          for (const updated of updatedItems) {
            itemMap.set(updated.id, updated);
          }
          this.currentShipmentItems = await reloadShipmentLineCosts(shipmentId);
        } else {
          invalidateSharedShipmentItemsCostingCache(shipmentId);
        }

        return updatedItems;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to update shipment items in bulk';
        throw err;
      } finally {
        this.saving = false;
      }
    },

    async deleteShipmentItem(id: number) {
      this.saving = true;
      this.error = null;
      try {
        const isReferenced = await globalShipmentRepository.checkShipmentItemStockReferences(id);
        if (isReferenced) {
          throw new Error(
            'Cannot delete item. This shipment item is referenced in Warehouse Stock.',
          );
        }

        await globalShipmentRepository.deleteShipmentItem(id);
        this.currentShipmentItems = this.currentShipmentItems.filter((item) => item.id !== id);
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to delete shipment item';
        throw err;
      } finally {
        this.saving = false;
      }
    },

    async deleteShipmentItemsBulk(shipmentId: number, ids: number[]) {
      if (ids.length === 0) return;
      this.saving = true;
      this.error = null;
      try {
        await globalShipmentRepository.deleteShipmentItemsBulk(shipmentId, ids);
        const idSet = new Set(ids);
        this.currentShipmentItems = this.currentShipmentItems.filter((item) => !idSet.has(item.id));
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to delete selected items';
        throw err;
      } finally {
        this.saving = false;
      }
    },

    async reorderShipmentItems(
      shipmentId: number,
      itemsOrder: { id: number; sort_order: number }[],
    ) {
      const orderMap = new Map(itemsOrder.map((row) => [row.id, row.sort_order]));
      const canPatchLocal =
        this.currentShipment?.id === shipmentId && this.currentShipmentItems.length > 0;
      const previousItems = canPatchLocal ? [...this.currentShipmentItems] : null;

      if (canPatchLocal && previousItems) {
        this.currentShipmentItems = previousItems
          .map((item) => ({
            ...item,
            sort_order: orderMap.get(item.id) ?? item.sort_order ?? 0,
          }))
          .sort((a, b) => (a.sort_order ?? 0) - (b.sort_order ?? 0));
      }

      this.error = null;
      try {
        await globalShipmentRepository.updateShipmentItemsOrder(itemsOrder);
      } catch (err: unknown) {
        if (previousItems) {
          this.currentShipmentItems = previousItems;
        }
        this.error = (err as Error).message || 'Failed to reorder shipment items';
        throw err;
      }
    },

    /**
     * Post sellable extras to warehouse bins (repeatable).
     */
    async postOutcomeStock(
      shipmentId: number,
      stockRows?: import('../repositories/globalShipmentRepository').PostShipmentOutcomeStockRow[] | null,
    ) {
      this.loading = true;
      this.error = null;
      try {
        const result = await globalShipmentRepository.postShipmentOutcomeStock(
          shipmentId,
          stockRows ?? null,
        );

        if (this.currentShipment?.id === shipmentId) {
          this.currentShipment = {
            ...this.currentShipment,
            status: 'received',
            stock_ready: result.stock_ready === true,
            inventory_added: result.stock_ready === true,
          };
        }

        await this.fetchShipmentDetails(shipmentId);
        return result;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to post stock';
        throw err;
      } finally {
        this.loading = false;
      }
    },

    /**
     * Receive: stamp landed_cost_bdt + post stock via post_shipment_outcome_stock.
     */
    async finalizeShipment(
      shipmentId: number,
      stockRows: FinalizeShipmentStockRow[],
    ): Promise<FinalizeShipmentResult> {
      this.loading = true;
      this.error = null;
      try {
        const mapped = stockRows.map((row) => ({
          shipment_item_id: row.shipment_item_id,
          location_id: row.location_id ?? null,
        }));

        const result = await globalShipmentRepository.postShipmentOutcomeStock(shipmentId, mapped);

        if (
          typeof result?.items_stamped !== 'number' ||
          typeof result?.stock_rows_posted !== 'number'
        ) {
          throw new Error('Invalid post response: missing stamp counts');
        }

        if (this.currentShipment?.id === shipmentId) {
          this.currentShipment = {
            ...this.currentShipment,
            status: 'received',
            stock_ready: result.stock_ready === true,
            inventory_added: result.stock_ready === true,
          };
        }

        await this.fetchShipmentDetails(shipmentId);
        return {
          shipment_id: result.shipment_id,
          items_stamped: result.items_stamped,
          stock_rows_posted: result.stock_rows_posted,
          stock_ready: result.stock_ready === true,
          wallet_posted: false,
          movement_id: result.movement_id,
        };
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to finalize shipment';
        throw err;
      } finally {
        this.loading = false;
      }
    },

    async ensureProgressTags(tenantId: number) {
      try {
        this.progressFlows = await globalShipmentRepository.listShipmentProgressFlows(tenantId, true);
        const flowId =
          this.currentShipment?.progress_flow_id ??
          this.progressFlows.find((flow) => flow.is_default)?.id ??
          null;
        if (!flowId) {
          this.progressTags = [];
          return;
        }
        const stages = await globalShipmentRepository.listShipmentProgressFlowStages(flowId, false);
        this.progressStagesByFlow[flowId] = stages;
        this.progressTags = stages.map((stage) => ({
          id: stage.tag_id,
          name: stage.name,
          slug: stage.slug,
          group_name: 'shipment_progress',
          sort_order: stage.sort_order,
          color: stage.color,
          is_active: stage.is_active,
        }));
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to load progress tags';
        throw err;
      }
    },

    async setProgressTag(shipmentId: number, tagId: number | null) {
      this.progressUpdating = true;
      this.error = null;
      try {
        const progressTag = await globalShipmentRepository.setShipmentProgressTag(
          shipmentId,
          tagId,
        );
        if (this.currentShipment?.id === shipmentId) {
          this.currentShipment = {
            ...this.currentShipment,
            progress_tag: progressTag,
            progress_tag_id: progressTag?.id ?? null,
          };
        }
        const idx = this.rows.findIndex((r) => r.id === shipmentId);
        const existingRow = this.rows[idx];
        if (existingRow) {
          this.rows[idx] = {
            ...existingRow,
            progress_tag: progressTag,
            progress_tag_id: progressTag?.id ?? null,
          };
        }
        return progressTag;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to update progress tag';
        throw err;
      } finally {
        this.progressUpdating = false;
      }
    },

    async rollbackShipmentToDraft(shipmentId: number) {
      this.loading = true;
      this.error = null;
      try {
        // 1. Check for invoice references
        const invoiceNos =
          await globalShipmentRepository.checkShipmentInvoiceReferences(shipmentId);
        if (invoiceNos.length > 0) {
          throw new Error(
            `Cannot rollback shipment. The following invoices contain stock from this shipment and must be deleted first: ${invoiceNos.join(', ')}`,
          );
        }

        // 2. Delete global_stocks associated with shipment items
        const itemIds = this.currentShipmentItems.map((item) => item.id);
        if (itemIds.length > 0) {
          const { error: deleteStocksError } = await supabase
            .from('global_stocks')
            .delete()
            .in('shipment_item_id', itemIds);
          if (deleteStocksError) throw deleteStocksError;
        }

        // 3. Update shipment status to Draft and stock_ready to false
        await this.updateShipment(shipmentId, {
          status: 'draft',
          stock_ready: false,
        });

        // 4. Reload details
        await this.fetchShipmentDetails(shipmentId);
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to rollback shipment';
        throw err;
      } finally {
        this.loading = false;
      }
    },

    async returnShipmentToVendor(
      shipmentId: number,
      itemsQty: Array<{ shipment_item_id: number; quantity: number }>,
      outcome: 'cash_refund' | 'store_credit',
    ) {
      this.loading = true;
      this.error = null;
      try {
        const res = await globalShipmentRepository.returnShipmentToVendor(shipmentId, itemsQty, outcome);
        await this.fetchShipmentDetails(shipmentId);
        return res;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to process vendor return';
        throw err;
      } finally {
        this.loading = false;
      }
    },

    // --- Public tracking token ---

    async generateTrackingToken(shipmentId: number) {
      this.error = null;
      try {
        const token = await globalShipmentRepository.generateTrackingToken(shipmentId);
        if (this.currentShipment?.id === shipmentId) {
          this.currentShipment = { ...this.currentShipment, public_tracking_token: token };
        }
        const idx = this.rows.findIndex((r) => r.id === shipmentId);
        if (idx >= 0) this.rows[idx] = { ...this.rows[idx]!, public_tracking_token: token };
        return token;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to generate tracking link';
        throw err;
      }
    },

    async revokeTrackingToken(shipmentId: number) {
      this.error = null;
      try {
        await globalShipmentRepository.revokeTrackingToken(shipmentId);
        if (this.currentShipment?.id === shipmentId) {
          this.currentShipment = { ...this.currentShipment, public_tracking_token: null };
        }
        const idx = this.rows.findIndex((r) => r.id === shipmentId);
        if (idx >= 0) this.rows[idx] = { ...this.rows[idx]!, public_tracking_token: null };
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to revoke tracking link';
        throw err;
      }
    },

    // --- Progress flow settings management ---

    async loadProgressFlows(tenantId: number, includeArchived = true) {
      return this.loadProgressTagsForSettings(tenantId, includeArchived);
    },

    async loadProgressTagsForSettings(tenantId: number, includeArchived = true) {
      this.error = null;
      try {
        this.progressFlows = await globalShipmentRepository.listShipmentProgressFlows(
          tenantId,
          includeArchived,
        );
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to load progress flows';
        throw err;
      }
    },

    async loadProgressFlowStages(flowId: number, includeArchived = true) {
      this.error = null;
      try {
        const stages = await globalShipmentRepository.listShipmentProgressFlowStages(
          flowId,
          includeArchived,
        );
        this.progressStagesByFlow[flowId] = stages;
        return stages;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to load progress stages';
        throw err;
      }
    },

    async createProgressFlow(tenantId: number, name: string) {
      this.error = null;
      try {
        const flow = await globalShipmentRepository.createShipmentProgressFlow(tenantId, name);
        this.progressFlows = [...this.progressFlows, flow].sort((a, b) => a.name.localeCompare(b.name));
        return flow;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to create progress flow';
        throw err;
      }
    },

    async updateProgressFlow(flowId: number, name: string) {
      this.error = null;
      try {
        const flow = await globalShipmentRepository.updateShipmentProgressFlow(flowId, name);
        const idx = this.progressFlows.findIndex((item) => item.id === flowId);
        if (idx >= 0) this.progressFlows[idx] = flow;
        return flow;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to update progress flow';
        throw err;
      }
    },

    async archiveProgressFlow(flowId: number, archive: boolean) {
      this.error = null;
      try {
        const flow = await globalShipmentRepository.archiveShipmentProgressFlow(flowId, archive);
        const idx = this.progressFlows.findIndex((item) => item.id === flowId);
        if (idx >= 0) this.progressFlows[idx] = flow;
        return flow;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to archive progress flow';
        throw err;
      }
    },

    async setDefaultProgressFlow(flowId: number) {
      this.error = null;
      try {
        const flow = await globalShipmentRepository.setDefaultShipmentProgressFlow(flowId);
        this.progressFlows = this.progressFlows.map((item) => ({
          ...item,
          is_default: item.id === flow.id,
        }));
        return flow;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to set default flow';
        throw err;
      }
    },

    async createProgressFlowStage(flowId: number, name: string, color?: string | null) {
      this.error = null;
      try {
        const stage = await globalShipmentRepository.createShipmentProgressFlowStage(flowId, name, color);
        const list = this.progressStagesByFlow[flowId] ?? [];
        this.progressStagesByFlow[flowId] = [...list, stage].sort((a, b) => a.sort_order - b.sort_order);
        return stage;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to create progress stage';
        throw err;
      }
    },

    async updateProgressFlowStage(flowId: number, flowStageId: number, fields: { name?: string; color?: string | null }) {
      this.error = null;
      try {
        const stage = await globalShipmentRepository.updateShipmentProgressFlowStage(flowStageId, fields);
        const list = this.progressStagesByFlow[flowId] ?? [];
        const idx = list.findIndex((item) => item.flow_stage_id === flowStageId);
        if (idx >= 0) list[idx] = stage;
        this.progressStagesByFlow[flowId] = [...list];
        return stage;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to update progress stage';
        throw err;
      }
    },

    async archiveProgressFlowStage(flowId: number, flowStageId: number, archive: boolean) {
      this.error = null;
      try {
        const stage = await globalShipmentRepository.archiveShipmentProgressFlowStage(flowStageId, archive);
        const list = this.progressStagesByFlow[flowId] ?? [];
        const idx = list.findIndex((item) => item.flow_stage_id === flowStageId);
        if (idx >= 0) list[idx] = stage;
        this.progressStagesByFlow[flowId] = [...list];
        return stage;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to archive progress stage';
        throw err;
      }
    },

    async reorderProgressFlowStages(flowId: number, flowStageIds: number[]) {
      this.error = null;
      try {
        await globalShipmentRepository.reorderShipmentProgressFlowStages(flowId, flowStageIds);
        const byId = Object.fromEntries(
          (this.progressStagesByFlow[flowId] ?? []).map((stage) => [stage.flow_stage_id, stage]),
        );
        this.progressStagesByFlow[flowId] = flowStageIds
          .map((id, idx) => ({ ...byId[id], sort_order: idx + 1 }))
          .filter(Boolean) as ShipmentProgressFlowStage[];
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to reorder progress stages';
        throw err;
      }
    },

    async setShipmentFlow(shipmentId: number, flowId: number) {
      this.progressUpdating = true;
      this.error = null;
      try {
        await globalShipmentRepository.setShipmentProgressFlow(shipmentId, flowId);
        const flow = this.progressFlows.find((item) => item.id === flowId) ?? null;
        const stages = await globalShipmentRepository.listShipmentProgressFlowStages(flowId, false);
        this.progressStagesByFlow[flowId] = stages;
        this.progressTags = stages.map((stage) => ({
          id: stage.tag_id,
          name: stage.name,
          slug: stage.slug,
          group_name: 'shipment_progress',
          sort_order: stage.sort_order,
          color: stage.color,
          is_active: stage.is_active,
        }));
        if (this.currentShipment?.id === shipmentId) {
          const currentTagId = this.currentShipment.progress_tag_id;
          const currentStillValid =
            currentTagId != null &&
            stages.some((stage) => stage.tag_id === currentTagId);
          this.currentShipment = {
            ...this.currentShipment,
            progress_flow_id: flowId,
            progress_flow: flow,
            progress_tag_id: currentStillValid
              ? (currentTagId ?? null)
              : (stages[0]?.tag_id ?? null),
          };
        }
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to set shipment flow';
        throw err;
      } finally {
        this.progressUpdating = false;
      }
    },

    async createSection(payload: CreateShipmentSectionPayload) {
      this.saving = true;
      this.error = null;
      try {
        const shipment = this.currentShipment?.id === payload.shipment_id ? this.currentShipment : null;
        const tenantId =
          payload.tenant_id ??
          shipment?.tenant_id ??
          (this.currentShipmentSections[0]?.tenant_id as number | undefined);

        if (!tenantId) {
          throw new Error('Tenant ID is required to create a section');
        }

        const vendorId =
          payload.vendor_id ??
          shipment?.vendor_id ??
          (this.currentShipmentSections[0]?.vendor_id as number | undefined);

        if (!vendorId) {
          throw new Error('Vendor is required on shipment or section to create a section');
        }

        const maxSortOrder =
          this.currentShipmentSections.length > 0
            ? Math.max(...this.currentShipmentSections.map((s) => s.sort_order ?? 0))
            : 0;

        const newSection = await shipmentSectionRepository.create({
          ...payload,
          tenant_id: tenantId,
          vendor_id: vendorId,
          sort_order: payload.sort_order ?? maxSortOrder + 1,
        });

        if (this.currentShipment?.id === payload.shipment_id) {
          this.currentShipmentSections.push(newSection);
          this.currentShipmentSections.sort((a, b) => a.sort_order - b.sort_order);
        }
        return newSection;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to create shipment section';
        throw err;
      } finally {
        this.saving = false;
      }
    },

    async updateSection(id: number, payload: UpdateShipmentSectionPayload) {
      this.saving = true;
      this.error = null;
      try {
        const updated = await shipmentSectionRepository.update(id, payload);
        const idx = this.currentShipmentSections.findIndex((s) => s.id === id);
        if (idx >= 0) {
          this.currentShipmentSections[idx] = updated;
          this.currentShipmentSections.sort((a, b) => a.sort_order - b.sort_order);
        }
        return updated;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to update shipment section';
        throw err;
      } finally {
        this.saving = false;
      }
    },

    async deleteSection(id: number) {
      this.saving = true;
      this.error = null;
      try {
        await shipmentSectionRepository.delete(id);
        this.currentShipmentSections = this.currentShipmentSections.filter((s) => s.id !== id);
        // Clear section_id on local items assigned to this section
        this.currentShipmentItems = this.currentShipmentItems.map((item) =>
          item.section_id === id ? { ...item, section_id: null } : item,
        );
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to delete shipment section';
        throw err;
      } finally {
        this.saving = false;
      }
    },

    async reorderSections(shipmentId: number, sectionIds: number[]) {
      this.saving = true;
      this.error = null;
      try {
        await shipmentSectionRepository.reorder(shipmentId, sectionIds);
        if (this.currentShipment?.id === shipmentId) {
          const sectionMap = new Map(this.currentShipmentSections.map((s) => [s.id, s]));
          this.currentShipmentSections = sectionIds
            .map((id, idx) => {
              const sec = sectionMap.get(id);
              return sec ? { ...sec, sort_order: idx } : null;
            })
            .filter((s): s is ShipmentSection => s !== null);
        }
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to reorder shipment sections';
        throw err;
      } finally {
        this.saving = false;
      }
    },

    async moveItemToSection(itemId: number, sectionId: number | null) {
      return this.updateShipmentItem(itemId, { section_id: sectionId });
    },

    async createShipmentCostEntry(
      shipmentId: number,
      payload: Partial<CostEntryDraft> & { cost_bucket: CostEntryDraft['cost_bucket'] },
    ) {
      this.saving = true;
      this.error = null;
      try {
        const created = await globalShipmentCostEntryRepository.upsert({
          shipment_id: shipmentId,
          cost_bucket: payload.cost_bucket,
          cost_component: payload.cost_component ?? 'subtotal',
          is_capitalizable: payload.is_capitalizable ?? true,
          description: payload.description ?? null,
          amount: payload.amount ?? 0,
          currency_id: payload.currency_id ?? this.currentShipment?.shipment_purchase_currency_id ?? null,
          metadata: payload.metadata ?? {},
        });
        const existingIdx = this.currentCostEntries.findIndex((e: any) => e.id === created.id);
        if (existingIdx >= 0) {
          this.currentCostEntries[existingIdx] = created as any;
        } else {
          this.currentCostEntries.push(created as any);
        }
        if (this.currentShipment?.id === shipmentId) {
          this.currentShipmentItems = await reloadShipmentLineCosts(shipmentId);
        }
        return created;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to create cost entry';
        throw err;
      } finally {
        this.saving = false;
      }
    },

    async updateShipmentCostEntry(
      id: number,
      payload: Partial<CostEntryDraft> & { cost_bucket: CostEntryDraft['cost_bucket'] },
    ) {
      this.saving = true;
      this.error = null;
      try {
        const shipmentId = this.currentShipment?.id;
        if (!shipmentId) throw new Error('Shipment ID missing');
        const updated = await globalShipmentCostEntryRepository.upsert({
          id,
          shipment_id: shipmentId,
          cost_bucket: payload.cost_bucket,
          cost_component: payload.cost_component ?? 'subtotal',
          is_capitalizable: payload.is_capitalizable ?? true,
          description: payload.description ?? null,
          amount: payload.amount ?? 0,
          currency_id: payload.currency_id ?? this.currentShipment?.shipment_purchase_currency_id ?? null,
          metadata: payload.metadata ?? {},
        });
        const existingIdx = this.currentCostEntries.findIndex((e: any) => e.id === id);
        if (existingIdx >= 0) {
          this.currentCostEntries[existingIdx] = updated as any;
        }
        if (this.currentShipment?.id === shipmentId) {
          this.currentShipmentItems = await reloadShipmentLineCosts(shipmentId);
        }
        return updated;
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to update cost entry';
        throw err;
      } finally {
        this.saving = false;
      }
    },

    async deleteShipmentCostEntry(id: number) {
      this.saving = true;
      this.error = null;
      try {
        await globalShipmentCostEntryRepository.remove(id);
        this.currentCostEntries = this.currentCostEntries.filter((e: any) => e.id !== id);
        const shipmentId = this.currentShipment?.id;
        if (shipmentId) {
          this.currentShipmentItems = await reloadShipmentLineCosts(shipmentId);
          await this.syncShipmentApBillsQuiet(shipmentId);
        }
      } catch (err: unknown) {
        this.error = (err as Error).message || 'Failed to delete cost entry';
        throw err;
      } finally {
        this.saving = false;
      }
    },
  },
});


