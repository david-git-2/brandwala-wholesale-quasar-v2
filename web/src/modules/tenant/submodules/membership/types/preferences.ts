export interface MembershipPreferenceSchema {
  ui?: {
    productBasedCosting?: {
      fileDetailsVisibleColumns?: string[];
      previewPrintVisibleColumns?: string[];
    };
    preorderCosting?: {
      excelExportColumns?: string[];
    };
    thriftShipment?: {
      detailsVisibleColumns?: string[];
    };
    procurementShipment?: {
      detailsVisibleColumns?: string[];
    };
    shopOrder?: {
      staffCatalogVisibleColumns?: string[];
      pricingListingsVisibleColumns?: string[];
    };
    billsPays?: {
      listCardLayout?: 'grid' | 'list';
    };
    appearance?: {
      darkMode?: boolean;
      density?: 'comfortable' | 'compact';
      navPinned?: boolean;
    };
    admin?: {
      workspaceTenant?: {
        id: number;
        slug: string;
      };
    };
  };
}

export const MEMBERSHIP_UI_PATHS = {
  productBasedCostingFileDetailsColumns: ['ui', 'productBasedCosting', 'fileDetailsVisibleColumns'],
  productBasedCostingPreviewPrintColumns: ['ui', 'productBasedCosting', 'previewPrintVisibleColumns'],
  preorderCostingExcelExportColumns: ['ui', 'preorderCosting', 'excelExportColumns'],
  thriftShipmentDetailsColumns: ['ui', 'thriftShipment', 'detailsVisibleColumns'],
  procurementShipmentDetailsColumns: ['ui', 'procurementShipment', 'detailsVisibleColumns'],
  shopOrderStaffCatalogVisibleColumns: ['ui', 'shopOrder', 'staffCatalogVisibleColumns'],
  shopOrderPricingListingsColumns: ['ui', 'shopOrder', 'pricingListingsVisibleColumns'],
  billsPaysListCardLayout: ['ui', 'billsPays', 'listCardLayout'],
  uiAppearanceDarkMode: ['ui', 'appearance', 'darkMode'],
  uiAppearanceDensity: ['ui', 'appearance', 'density'],
  uiAppearanceNavPinned: ['ui', 'appearance', 'navPinned'],
  adminWorkspaceTenant: ['ui', 'admin', 'workspaceTenant'],
} as const;

export type MembershipUiPathKey = keyof typeof MEMBERSHIP_UI_PATHS;

export const LEGACY_MEMBERSHIP_PREFERENCE_KEYS: Record<string, MembershipUiPathKey> = {
  'ui.productBasedCosting.fileDetailsVisibleColumns': 'productBasedCostingFileDetailsColumns',
  'ui.productBasedCosting.previewPrintVisibleColumns': 'productBasedCostingPreviewPrintColumns',
  'ui.thriftShipment.detailsVisibleColumns': 'thriftShipmentDetailsColumns',
  'ui.procurementShipment.detailsVisibleColumns': 'procurementShipmentDetailsColumns',
  'ui.shopOrder.staffCatalogVisibleColumns': 'shopOrderStaffCatalogVisibleColumns',
  'ui.shopOrder.pricingListingsVisibleColumns': 'shopOrderPricingListingsColumns',
};
