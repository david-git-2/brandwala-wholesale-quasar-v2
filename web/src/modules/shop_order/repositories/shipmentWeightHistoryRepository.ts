import { supabase } from 'src/boot/supabase';

export interface ProductShipmentWeightHistoryRow {
  shipment_item_id: number;
  shipment_id: number;
  shipment_name: string;
  shipment_status: string;
  received_date: string | null;
  created_at: string;
  ordered_quantity: number;
  product_weight: number | null;
  package_weight: number | null;
  total_weight: number | null;
}

export async function listProductRecentShipmentWeights(
  tenantId: number,
  productId: number,
  limit = 8,
): Promise<ProductShipmentWeightHistoryRow[]> {
  const { data, error } = await supabase.rpc('list_product_recent_shipment_weights', {
    p_tenant_id: tenantId,
    p_product_id: productId,
    p_limit: limit,
  });

  if (error) {
    throw error;
  }

  return (data ?? []) as ProductShipmentWeightHistoryRow[];
}
