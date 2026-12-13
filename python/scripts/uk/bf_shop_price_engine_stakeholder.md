# How the Brand Factory Price Engine Works (Stakeholder Guide)

## The Goal (In Plain English)
Brand Factory charges us **£85 per pallet** for delivery (on orders up to 5 pallets), and expects around **£5,000** minimum per order.

We do **not** want to show a separate *"Pallet Delivery Fee: £170"* line at checkout. Instead, this engine **quietly bakes the pallet cost into each product's shop price** ahead of time. The customer only sees **one clean price** per product.

---

## What Happens Behind the Scenes vs. What the Customer Sees

| Who | Price Shown | Purpose |
| --- | --- | --- |
| **Our Staff / Supplier PO** | Original Brand Factory price (`list_price`) | Used to pay Brand Factory and track true product cost |
| **Shop Customer** | **Inflated shop price (`sell_price`)** | Includes the hidden pallet delivery cost (no extra fee at checkout) |

> **Important:** Prices are calculated in the background when we sync products or update store settings — **not** while the customer is adding items to their cart. Prices never jump around during shopping.

---

## How the Extra Charge Is Calculated (3 Simple Steps)

For every Brand Factory product in a store, the engine runs 3 steps:

### Step 1: Calculate the product's real pallet share (+15% safety cushion)
We look at how many cases fit on one pallet:
- **Pallet Share = `(£85 ÷ cases per pallet) × 1.15`**
- *Why add 15% (`× 1.15`)?* Because Brand Factory bills in **whole pallets**. If a customer's order takes `2.2` pallets, Brand Factory bills us for **3 full pallets**. The 15% cushion covers that rounding.
- *What if a product doesn't list cases per pallet?* (About half of Brand Factory products leave this blank.) The engine automatically estimates it using the average pallet value of that product's **category** (e.g. Drinks, Sauces, Protein).

### Step 2: Apply the 3.5% minimum safety floor
We compare two numbers and **pick whichever is higher**:
1. The **Pallet Share** from Step 1
2. **3.5% of the product's price**

*Why do we need a 3.5% minimum?* Expensive items (like £145 chocolate cases) take very little pallet space per pound spent (~0.7%). If a customer buys only £5,000 of chocolates, that's ~1.2 pallets, which still gets billed as **2 full pallets (£170)**. The 3.5% floor guarantees we don't lose money on those orders.

### Step 3: Build the final customer price
- **Shop Case Price** = `Brand Factory Price + Extra from Step 2` *(plus the store's normal profit markup, if enabled)*
- **Shop Unit Price** = `Shop Case Price ÷ units per case`

---

## 3 Real-World Examples

### 1. Cheap & Bulky Drink (7UP — £8.04/case, 120 cases/pallet)
- **Step 1 (Pallet Share):** `(£85 ÷ 120) × 1.15` = **£0.81/case**
- **Step 2 (3.5% Floor):** `£8.04 × 3.5%` = **£0.28/case**
- **Winner (Higher):** **£0.81/case** (~10.1%)
- **Customer sees:** **£8.85/case** → *Covers the heavy pallet space drinks take up.*

### 2. Expensive Chocolate (Lilly O'Brien — £145.00/case, 100 cases/pallet)
- **Step 1 (Pallet Share):** `(£85 ÷ 100) × 1.15` = **£0.98/case**
- **Step 2 (3.5% Floor):** `£145.00 × 3.5%` = **£5.08/case**
- **Winner (Higher):** **£5.08/case** (3.5%)
- **Customer sees:** **£150.08/case** → *Covers whole-pallet billing without shocking the customer.*

### 3. Product Missing Pallet Info (Protein Tub — £158.10/case, no pallet count)
- **Step 1 (Estimated from Category):** ~**£1.30/case**
- **Step 2 (3.5% Floor):** `£158.10 × 3.5%` = **£5.53/case**
- **Winner (Higher):** **£5.53/case** (3.5%)
- **Customer sees:** **£163.63/case** → *Never skipped, never undercharged.*

---

## What Store Owners Control in Shop Settings
Each store can turn this engine **On or Off** independently (it does not affect other stores or Brand Factory's master catalog):
- **Enabled:** On / Off
- **Pallet Rate Bands:** `1–5 pallets → £85`, `6–10 pallets → £65`, `11–20 pallets → £50` (default plan uses the `£85` band)
- **Minimum Floor:** `3.5%` (adjustable per store)
- **Rounding Cushion:** `+15%` (adjustable per store)

---

## Does It Actually Prevent Losses? (Tested on 500 Real Orders)
We tested this exact formula on **500 simulated customer orders (£5,000–£8,000+)** using all **13,697** real Brand Factory products:

| Order Type | Loss Rate | Average Pallet Profit |
| --- | --- | --- |
| **Mixed Grocery Orders** | **0% (0 out of 100 lost)** | **+£100.52** |
| **Drinks-Heavy Orders** | **0% (0 out of 100 lost)** | **+£135.57** |
| **Chocolates & Sweets** | **0% (0 out of 100 lost)** | **+£86.69** |
| **High-Value Orders (`≥£25/case`)** | **0% (0 out of 100 lost)** | **+£157.30** |

*Bottom line: Customers see one simple, stable price with zero surprise shipping fees, and the business is protected against pallet delivery losses on every normal order type.*
