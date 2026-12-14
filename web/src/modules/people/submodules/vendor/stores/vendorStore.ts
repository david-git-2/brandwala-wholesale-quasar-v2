import { defineStore } from 'pinia';

import { handleApiFailure, showSuccessNotification } from 'src/utils/appFeedback';
import { vendorService } from '../services/vendorService';
import type {
  VendorCreateInput,
  VendorDeleteInput,
  VendorStoreState,
  VendorUpdateInput,
} from '../types';

function vendorTenantKey(tenantId?: number | null): string {
  if (tenantId === undefined) return 'unset';
  if (tenantId === null) return 'null';
  return String(tenantId);
}

export const useVendorStore = defineStore('vendor', {
  state: (): VendorStoreState => ({
    items: [],
    loadedTenantKey: null,
    markets: [],
    loading: false,
    saving: false,
    error: null,
  }),

  actions: {
    clearError() {
      this.error = null;
    },

    async fetchVendors(tenantId?: number | null, forceReload = false) {
      const key = vendorTenantKey(tenantId);
      if (!forceReload && this.loadedTenantKey === key) {
        return { success: true, data: this.items };
      }
      if (this.loadedTenantKey !== key) {
        this.items = [];
      }
      this.loading = true;
      this.error = null;

      try {
        const result = await vendorService.listVendors(tenantId);

        if (!result.success) {
          this.error = result.error ?? 'Failed to load vendors.';
          handleApiFailure(result, this.error);
          return result;
        }

        this.items = result.data ?? [];
        this.loadedTenantKey = key;
        return result;
      } finally {
        this.loading = false;
      }
    },

    async getVendorById(id: number, tenantId?: number | null) {
      this.loading = true;
      this.error = null;

      try {
        const result = await vendorService.getVendorById(id, tenantId);

        if (!result.success) {
          this.error = result.error ?? 'Failed to load vendor details.';
          handleApiFailure(result, this.error);
        }

        return result;
      } finally {
        this.loading = false;
      }
    },

    async fetchMarkets(forceReload = false) {
      if (!forceReload && this.markets.length > 0) {
        return { success: true, data: this.markets };
      }
      const result = await vendorService.listVendorMarkets();

      if (!result.success) {
        this.error = result.error ?? 'Failed to load markets.';
        handleApiFailure(result, this.error);
        return result;
      }

      this.markets = result.data ?? [];
      return result;
    },

    async checkCodeAvailability(code: string, tenantId?: number | null, excludeId?: number | null) {
      return vendorService.isVendorCodeAvailable(code, tenantId, excludeId);
    },

    async createVendor(payload: VendorCreateInput) {
      this.saving = true;
      this.error = null;

      try {
        const result = await vendorService.createVendor(payload);

        if (!result.success) {
          this.error = result.error ?? 'Failed to create vendor.';
          handleApiFailure(result, this.error);
          return result;
        }

        if (result.data && this.loadedTenantKey === vendorTenantKey(payload.tenant_id)) {
          this.items.push(result.data);
        }
        showSuccessNotification('Vendor created successfully.');
        return result;
      } finally {
        this.saving = false;
      }
    },

    async updateVendor(payload: VendorUpdateInput) {
      this.saving = true;
      this.error = null;

      try {
        const result = await vendorService.updateVendor(payload);

        if (!result.success) {
          this.error = result.error ?? 'Failed to update vendor.';
          handleApiFailure(result, this.error);
          return result;
        }

        if (result.data && this.loadedTenantKey === vendorTenantKey(payload.tenant_id)) {
          const index = this.items.findIndex((item) => item.id === result.data?.id);

          if (index >= 0) {
            this.items.splice(index, 1, result.data);
          }
        }

        showSuccessNotification('Vendor updated successfully.');
        return result;
      } finally {
        this.saving = false;
      }
    },

    async deleteVendor(payload: VendorDeleteInput) {
      this.saving = true;
      this.error = null;

      try {
        const result = await vendorService.deleteVendor(payload);

        if (!result.success) {
          this.error = result.error ?? 'Failed to delete vendor.';
          handleApiFailure(result, this.error);
          return result;
        }

        if (this.loadedTenantKey === vendorTenantKey(payload.tenant_id)) {
          this.items = this.items.filter((item) => item.id !== payload.id);
        }
        showSuccessNotification('Vendor deleted successfully.');
        return result;
      } finally {
        this.saving = false;
      }
    },
  },
});
