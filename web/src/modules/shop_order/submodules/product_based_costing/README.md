# `product_based_costing` Module

- **Purpose:** Shop-order product-based costing files (`parentModuleKey: 'shop_order'`), accessible to Admin and Staff.
- **Routes:** `/app/product-based-costing`.
- **Tables:** `product_based_costing_files`, `product_based_costing_items` (linked to `products`).
- **Note:** Separate from [`../../../preorder_costing_file/`](../../../preorder_costing_file/README.md) (link-based preorder files). Not a V2 of that module.
- **Specification:** [`PBC_COSTING.md`](./PBC_COSTING.md) (formulas, statuses, UI vs SQL). Commons module 41.
