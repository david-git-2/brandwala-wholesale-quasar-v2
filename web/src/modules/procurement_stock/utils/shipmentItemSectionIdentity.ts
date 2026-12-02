import type { GlobalShipmentItem } from '../repositories/globalShipmentRepository';

export type ShipmentItemIdentity = {
  product_id?: number | null;
  barcode?: string | null;
  product_code?: string | null;
  section_id?: number | null;
};

export const shipmentItemIdentityMatches = (
  existing: GlobalShipmentItem,
  candidate: ShipmentItemIdentity,
): boolean => {
  if (candidate.product_id == null || existing.product_id == null) return false;
  return existing.product_id === candidate.product_id;
};

/** Same product_id may repeat on another section; not within the target section. */
export const shipmentItemExistsInSection = (
  items: GlobalShipmentItem[],
  candidate: ShipmentItemIdentity,
  targetSectionId: number | null,
  shipmentHasSections: boolean,
): boolean => {
  return items.some((item) => {
    if (shipmentHasSections && item.section_id !== targetSectionId) return false;
    return shipmentItemIdentityMatches(item, candidate);
  });
};
