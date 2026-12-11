import type { PpOrderLineStatus } from '../types/ppPurchaseRequest';
import type { PpLineQuantityStatusKey } from './ppOrderLineQuantityStatus';

export const ppPlacementCellClass = (value: PpLineQuantityStatusKey) =>
  `pp-order-line-tone--placement-${value}`;

export const ppStatusCellClass = (value: PpOrderLineStatus) =>
  `pp-order-line-tone--status-${value}`;
