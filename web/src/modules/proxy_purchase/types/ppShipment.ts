export type PpShipmentStatus = 'draft' | 'in_transit' | 'received' | 'cancelled';

export type PpShipment = {
  id: number;
  tenant_id: number;
  name: string;
  shipment_code: string;
  status: PpShipmentStatus;
  pp_cargo_group_id?: number | null;
  cargo_bill_id?: number | null;
  cargo_bill_status?: string | null;
  cargo_bill_currency_code?: string | null;
  cargo_bill_total_amount?: number | null;
  cargo_bill_note?: string | null;
  created_at: string;
};

export const PP_SHIPMENT_STATUS_LABELS: Record<PpShipmentStatus, string> = {
  draft: 'Draft',
  in_transit: 'In transit',
  received: 'Received',
  cancelled: 'Cancelled',
};

export type PpShipmentSelectOption = {
  value: number | null;
  label: string;
  name: string;
  shipmentCode: string;
};

export const PP_SHIPMENT_NONE_SELECT_OPTION: PpShipmentSelectOption = {
  value: null,
  label: 'None',
  name: 'None',
  shipmentCode: '',
};

export function toPpShipmentSelectOption(shipment: PpShipment): PpShipmentSelectOption {
  const name = shipment.name?.trim() ?? '';
  const shipmentCode = shipment.shipment_code?.trim() ?? '';
  return {
    value: shipment.id,
    label: name || shipmentCode || `#${shipment.id}`,
    name: name || shipmentCode || `#${shipment.id}`,
    shipmentCode,
  };
}

export function buildPpShipmentSelectOptions(shipments: PpShipment[]): PpShipmentSelectOption[] {
  return [
    PP_SHIPMENT_NONE_SELECT_OPTION,
    ...shipments.map(toPpShipmentSelectOption),
  ];
}