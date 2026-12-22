<template>
  <div class="wf-dashboard-wrap">
    <TfCraftTabs
      v-model="activeTab"
      :tabs="dashboardTabs"
      aria-label="Dashboard sections"
      count-visibility="positive"
    />

    <div v-if="activeTab === 'ops'" class="wf-bento-grid">
    <section
      v-for="card in bentoCards"
      :key="card.id"
      class="wf-bento-card"
      :class="[
        `wf-bento-card--span-${card.span ?? 4}`,
        { 'wf-bento-card--tall': card.tall },
      ]"
    >
      <header class="wf-card-header row items-center q-gutter-x-sm no-wrap">
        <span class="wf-card-icon-wrap row items-center justify-center">
          <q-icon :name="card.icon" size="15px" />
        </span>
        <span class="wf-card-title">{{ card.title }}</span>
      </header>

      <!-- State SVG cards (Collection Log, Shipments): 1-column rows with big SVG + status name + big number -->
      <template v-if="card.rightVisual === 'state_svg'">
        <div class="wf-collection-grid">
          <button
            v-for="chip in primaryChips(card)"
            :key="chip.key"
            type="button"
            class="wf-collection-tile row items-center justify-between no-wrap"
            :class="`wf-tile--${chip.tone}`"
            @click="onStateCardTileClick(card.id)"
          >
            <div class="row items-center q-gutter-x-md min-width-0 no-wrap">
              <!-- Big detailed SVG per state -->
              <svg
                viewBox="0 0 88 76"
                fill="none"
                xmlns="http://www.w3.org/2000/svg"
                class="wf-collection-svg"
                aria-hidden="true"
              >
                <rect x="14" y="10" width="62" height="56" rx="12" class="wf-svg-sheet-back" />
                <rect x="8" y="14" width="62" height="52" rx="11" class="wf-svg-sheet" />
                <path
                  d="M8 25C8 18.9249 12.9249 14 19 14H59C65.0751 14 70 18.9249 70 25V27H8V25Z"
                  :class="`wf-svg-header--${chip.tone}`"
                />
                <template v-if="chip.key === 'today' || chip.key === 'tomorrow'">
                  <rect x="22" y="9" width="4" height="9" rx="2" class="wf-svg-ring" />
                  <rect x="52" y="9" width="4" height="9" rx="2" class="wf-svg-ring" />
                </template>
                <rect x="17" y="36" width="24" height="4" rx="2" class="wf-svg-line" />
                <rect x="17" y="45" width="18" height="4" rx="2" class="wf-svg-line-muted" />
                <circle cx="64" cy="52" r="14" :class="`wf-svg-badge--${chip.tone}`" />

                <path
                  v-if="chip.key === 'overdue'"
                  d="M64 45.5V53M64 57.2H64.01"
                  stroke="white"
                  stroke-width="2.4"
                  stroke-linecap="round"
                />
                <path
                  v-else-if="chip.key === 'yesterday'"
                  d="M57.5 52A6.5 6.5 0 1 0 60 46.8M57.5 44.5V48H61"
                  stroke="white"
                  stroke-width="2"
                  stroke-linecap="round"
                  stroke-linejoin="round"
                />
                <path
                  v-else-if="chip.key === 'today'"
                  d="M58.2 52L62.1 55.9L69.8 48.2"
                  stroke="white"
                  stroke-width="2.2"
                  stroke-linecap="round"
                  stroke-linejoin="round"
                />
                <path
                  v-else-if="chip.key === 'draft'"
                  d="M59.2 56.5L60.2 52.8L66.8 46.2C67.4 45.6 68.4 45.6 69 46.2L69.8 47C70.4 47.6 70.4 48.6 69.8 49.2L63.2 55.8L59.2 56.5Z"
                  stroke="white"
                  stroke-width="1.9"
                  stroke-linecap="round"
                  stroke-linejoin="round"
                />
                <path
                  v-else-if="chip.key === 'in_transit'"
                  d="M56.5 54H68.5M64.5 49.5L69 54L64.5 58.5M56.5 49.5H62"
                  stroke="white"
                  stroke-width="2"
                  stroke-linecap="round"
                  stroke-linejoin="round"
                />
                <path
                  v-else
                  d="M58.5 52H69.5M65.5 47.8L69.7 52L65.5 56.2"
                  stroke="white"
                  stroke-width="2.1"
                  stroke-linecap="round"
                  stroke-linejoin="round"
                />
              </svg>

              <span class="wf-tile-name ellipsis">{{ chip.label }}</span>
            </div>

            <span class="wf-tile-num">{{
              card.id === 'collection_log' && isCollectionLogLoading ? '…' : chip.count
            }}</span>
          </button>
        </div>

        <div class="row justify-end">
          <button
            type="button"
            class="wf-card-cta row items-center q-gutter-x-xs"
            @click="onStateCardViewAll(card.id)"
          >
            <span>View all</span>
            <q-icon name="ph ph-arrow-right" size="13px" />
          </button>
        </div>
      </template>

      <!-- Shipments: 1-column ship-SVG state rows on left, big total + View all on right -->
      <div v-else-if="card.rightVisual === 'ship_total'" class="wf-card-body">
        <div class="wf-collection-grid">
          <button
            v-for="chip in primaryChips(card)"
            :key="chip.key"
            type="button"
            class="wf-collection-tile wf-collection-tile--compact row items-center justify-between no-wrap"
            :class="`wf-tile--${chip.tone}`"
          >
            <div class="row items-center q-gutter-x-sm min-width-0 no-wrap">
              <!-- Draft: Shipping container SVG with edit badge -->
              <svg
                v-if="chip.key === 'draft'"
                viewBox="0 0 64 44"
                fill="none"
                xmlns="http://www.w3.org/2000/svg"
                class="wf-ship-state-svg"
                aria-hidden="true"
              >
                <rect
                  x="6"
                  y="9"
                  width="46"
                  height="26"
                  rx="4"
                  class="wf-container-draft-body"
                />
                <!-- Corrugated ribs -->
                <path
                  d="M14 14V30M21 14V30M28 14V30M35 14V30M42 14V30"
                  class="wf-container-draft-rib"
                  stroke-width="1.8"
                  stroke-linecap="round"
                />
                <!-- Corner posts -->
                <rect x="4" y="7" width="4" height="30" rx="1.5" class="wf-container-post-muted" />
                <rect x="50" y="7" width="4" height="30" rx="1.5" class="wf-container-post-muted" />
                <!-- Draft edit badge -->
                <circle cx="51" cy="31" r="9" class="wf-svg-badge--warning" />
                <path
                  d="M47.8 33.8L48.6 31.1L53 26.7C53.4 26.3 54 26.3 54.4 26.7L55 27.3C55.4 27.7 55.4 28.3 55 28.7L50.6 33.1L47.8 33.8Z"
                  stroke="white"
                  stroke-width="1.4"
                  stroke-linecap="round"
                  stroke-linejoin="round"
                />
              </svg>

              <!-- In transit: Solid corrugated container SVG with motion lines & transit badge -->
              <svg
                v-else
                viewBox="0 0 64 44"
                fill="none"
                xmlns="http://www.w3.org/2000/svg"
                class="wf-ship-state-svg"
                aria-hidden="true"
              >
                <!-- Motion lines -->
                <path
                  d="M2 16H7M1 22H6M3 28H7"
                  class="wf-container-motion"
                  stroke-width="1.8"
                  stroke-linecap="round"
                />
                <!-- Container body -->
                <rect
                  x="10"
                  y="9"
                  width="44"
                  height="26"
                  rx="4"
                  class="wf-container-transit-body"
                />
                <!-- Corrugated ribs -->
                <path
                  d="M18 14V30M25 14V30M32 14V30M39 14V30M46 14V30"
                  class="wf-container-transit-rib"
                  stroke-width="1.8"
                  stroke-linecap="round"
                />
                <!-- Corner posts -->
                <rect x="8" y="7" width="4" height="30" rx="1.5" class="wf-container-post" />
                <rect x="52" y="7" width="4" height="30" rx="1.5" class="wf-container-post" />
                <!-- Transit arrow badge -->
                <circle cx="52" cy="31" r="9" class="wf-svg-badge--info" />
                <path
                  d="M48 31H56M52.8 27.8L56 31L52.8 34.2"
                  stroke="white"
                  stroke-width="1.7"
                  stroke-linecap="round"
                  stroke-linejoin="round"
                />
              </svg>

              <span class="wf-tile-name ellipsis">{{ chip.label }}</span>
            </div>

            <span class="wf-tile-num wf-tile-num--sm">{{
              isShipmentsLoading ? '…' : chip.count
            }}</span>
          </button>
        </div>

        <div class="wf-right-col column items-end justify-between">
          <div class="wf-attention-top column items-end">
            <div class="wf-attention-num">{{
              isShipmentsLoading ? '…' : card.attentionTotal
            }}</div>
            <div class="wf-attention-label">{{ card.attentionLabel }}</div>
          </div>

          <button
            type="button"
            class="wf-card-cta row items-center q-gutter-x-xs"
            @click="onShipmentsViewAll"
          >
            <span>View all</span>
            <q-icon name="ph ph-arrow-right" size="13px" />
          </button>
        </div>
      </div>

      <!-- Unpaid AR/AP Bills: Person name + status + due amount below on left, total count + total amount + View all on right -->
      <div v-else-if="card.rightVisual === 'person_amounts'" class="wf-card-body">
        <div class="wf-person-list">
          <div
            v-if="!isUnpaidBillsLoading && (!card.personRows || card.personRows.length === 0)"
            class="text-caption text-grey-6 q-py-xs"
          >
            No unpaid bills
          </div>
          <div
            v-for="row in card.personRows"
            :key="row.id"
            class="wf-person-row"
            @click="onUnpaidBillRowClick(card.id, row.id)"
          >
            <div class="row items-center justify-between no-wrap q-gutter-x-xs">
              <div class="row items-center q-gutter-x-xs min-width-0 no-wrap">
                <span class="wf-chip-dot" :class="`wf-dot--${row.tone}`" />
                <span class="wf-person-name ellipsis">{{ row.person }}</span>
              </div>
              <span class="wf-bill-tag" :class="`wf-chip--${row.tone}`">
                {{ row.statusLabel }}
              </span>
            </div>
            <div class="wf-person-due">Due {{ row.dueAmount }}</div>
          </div>
        </div>

        <div class="wf-right-col column items-end justify-between">
          <div class="wf-attention-top column items-end">
            <div class="wf-attention-num">{{
              isUnpaidBillsLoading ? '…' : card.attentionTotal
            }}</div>
            <div class="wf-attention-label">{{ card.attentionLabel }}</div>
            <div v-if="card.subNote" class="wf-attention-amount">
              {{ isUnpaidBillsLoading ? '…' : card.subNote }}
            </div>
          </div>

          <button
            type="button"
            class="wf-card-cta row items-center q-gutter-x-xs"
            @click="onUnpaidBillsViewAll(card.id)"
          >
            <span>View all</span>
            <q-icon name="ph ph-arrow-right" size="13px" />
          </button>
        </div>
      </div>

      <!-- Proxy Purchase: Top big count + proportional pipeline bar + 2-column stats -->
      <div v-else-if="card.rightVisual === 'split_bar'" class="wf-alt-body">
        <div class="row items-baseline justify-between no-wrap">
          <div class="row items-baseline q-gutter-x-sm">
            <span class="wf-alt-hero-num">{{
              isProxyPurchaseLoading ? '…' : card.attentionTotal
            }}</span>
            <span class="wf-attention-label">{{ card.attentionLabel }}</span>
          </div>
          <button
            type="button"
            class="wf-card-cta row items-center q-gutter-x-xs"
            @click="onProxyPurchaseViewAll"
          >
            <span>View all</span>
            <q-icon name="ph ph-arrow-right" size="13px" />
          </button>
        </div>

        <div class="wf-seg-track">
          <div
            v-for="chip in primaryChips(card)"
            :key="chip.key"
            class="wf-seg-fill"
            :class="`wf-fill--${chip.tone}`"
            :style="{ flexGrow: chip.count }"
          />
        </div>

        <div class="wf-split-cols">
          <div
            v-for="chip in primaryChips(card)"
            :key="chip.key"
            class="wf-split-stat"
          >
            <div class="row items-center q-gutter-x-xs">
              <span class="wf-chip-dot" :class="`wf-dot--${chip.tone}`" />
              <span class="wf-split-stat-label">{{ chip.label }}</span>
            </div>
            <div class="wf-split-stat-num">{{
              isProxyPurchaseLoading ? '…' : chip.count
            }}</div>
          </div>
        </div>
      </div>

      <!-- Unsold Stock: SVG ring + value hero + 3-column stock breakdown -->
      <div v-else-if="card.rightVisual === 'stock_ring'" class="wf-alt-body">
        <div class="row items-center justify-between no-wrap q-gutter-x-md">
          <div class="row items-center q-gutter-x-md no-wrap">
            <svg viewBox="0 0 64 64" class="wf-stock-ring-svg" aria-hidden="true">
              <circle cx="32" cy="32" r="24" class="wf-ring-track" />
              <circle
                v-for="seg in stockRingSegments(card)"
                :key="seg.key"
                cx="32"
                cy="32"
                r="24"
                class="wf-ring-seg"
                :class="`wf-ring--${seg.tone}`"
                :stroke-dasharray="seg.dashArray"
                :stroke-dashoffset="seg.dashOffset"
              />
            </svg>
            <div>
              <div class="wf-alt-hero-num">{{
                isUnsoldStockLoading ? '…' : card.attentionTotal
              }}</div>
              <div class="wf-attention-label">{{ card.attentionLabel }}</div>
              <div v-if="card.subNote" class="wf-stock-val">{{
                isUnsoldStockLoading ? '…' : card.subNote
              }}</div>
            </div>
          </div>

          <button
            type="button"
            class="wf-card-cta row items-center q-gutter-x-xs"
            @click="onUnsoldStockViewAll"
          >
            <span>View all</span>
            <q-icon name="ph ph-arrow-right" size="13px" />
          </button>
        </div>

        <div class="wf-stock-cols">
          <div
            v-for="chip in primaryChips(card)"
            :key="chip.key"
            class="wf-stock-col"
          >
            <div class="row items-center q-gutter-x-xs no-wrap">
              <span class="wf-chip-dot" :class="`wf-dot--${chip.tone}`" />
              <span class="wf-split-stat-label ellipsis">{{ chip.label }}</span>
            </div>
            <div class="wf-stock-col-num">{{
              isUnsoldStockLoading ? '…' : chip.count.toLocaleString()
            }}</div>
          </div>
        </div>
      </div>

      <!-- Tasks: Header count + horizontal progress meters -->
      <div v-else-if="card.rightVisual === 'task_bars'" class="wf-alt-body">
        <div class="row items-baseline justify-between no-wrap">
          <div class="row items-baseline q-gutter-x-sm">
            <span class="wf-alt-hero-num">{{
              isTasksLoading ? '…' : card.attentionTotal
            }}</span>
            <span class="wf-attention-label">{{ card.attentionLabel }}</span>
          </div>
          <button
            type="button"
            class="wf-card-cta row items-center q-gutter-x-xs"
            @click="onTasksViewAll"
          >
            <span>View all</span>
            <q-icon name="ph ph-arrow-right" size="13px" />
          </button>
        </div>

        <div class="wf-task-bars">
          <div
            v-for="chip in primaryChips(card)"
            :key="chip.key"
            class="wf-task-bar-row"
          >
            <span class="wf-task-bar-label">{{ chip.label }}</span>
            <div class="wf-task-track">
              <div
                class="wf-task-fill"
                :class="`wf-fill--${chip.tone}`"
                :style="{ width: `${Math.round((chip.count / Number(card.attentionTotal || 1)) * 100)}%` }"
              />
            </div>
            <span class="wf-task-bar-num">{{
              isTasksLoading ? '…' : chip.count
            }}</span>
          </div>
        </div>
      </div>

      <!-- Orders: Chips column on left, big Need Attention total + View all on right -->
      <div v-else class="wf-card-body">
        <div class="wf-state-col">
          <div class="wf-chip-wrap">
            <span
              v-for="chip in primaryChips(card)"
              :key="chip.key"
              class="wf-status-chip"
              :class="`wf-chip--${chip.tone}`"
            >
              <span class="wf-chip-dot" :class="`wf-dot--${chip.tone}`" />
              <span class="wf-chip-label">{{ chip.label }}</span>
              <span class="wf-chip-count">{{ chip.count }}</span>
            </span>
          </div>

          <div
            v-if="secondaryChips(card).length"
            class="wf-secondary-line row items-center q-gutter-x-xs"
          >
            <span v-if="card.secondaryPrefix" class="wf-secondary-prefix">
              {{ card.secondaryPrefix }}
            </span>
            <span
              v-for="chip in secondaryChips(card)"
              :key="chip.key"
              class="wf-status-chip wf-status-chip--quiet"
            >
              <span class="wf-chip-label">{{ chip.label }}</span>
              <span class="wf-chip-count">{{ chip.count }}</span>
            </span>
          </div>

          <div
            v-if="card.id === 'orders' && orderVendorRows.length"
            class="wf-order-vendor-list"
          >
            <div
              v-for="vRow in orderVendorRows"
              :key="vRow.vendor_code ?? vRow.vendor_name"
              class="wf-order-vendor-row row items-center justify-between no-wrap q-gutter-x-xs"
            >
              <span class="wf-order-vendor-name ellipsis">{{ vRow.vendor_name }}</span>
              <span class="wf-vendor-pill wf-chip--info">
                {{ vRow.confirmed }}
              </span>
            </div>
          </div>
        </div>

        <div class="wf-right-col column items-end justify-between">
          <div class="wf-attention-top column items-end">
            <div class="wf-attention-num">{{
              (card.id === 'orders' && isOrdersLoading) ||
              (card.id === 'dropship_orders' && isDropshipOrdersLoading)
                ? '…'
                : card.attentionTotal
            }}</div>
            <div class="wf-attention-label">{{ card.attentionLabel }}</div>
            <div v-if="card.subNote" class="wf-attention-sub">
              {{ card.subNote }}
            </div>
          </div>

          <button
            type="button"
            class="wf-card-cta row items-center q-gutter-x-xs"
            @click="onTotalCardViewAll(card.id)"
          >
            <span>View all</span>
            <q-icon name="ph ph-arrow-right" size="13px" />
          </button>
        </div>
      </div>
    </section>
  </div>

  <!-- Tab 3: Dropshipper Courier Money -->
  <div v-else-if="activeTab === 'courier'" class="wf-bento-grid">
    <!-- Total Courier COD Hero Card -->
    <section class="wf-bento-card wf-cash-total-card">
      <header class="wf-card-header row items-center justify-between no-wrap">
        <div class="row items-center q-gutter-x-sm no-wrap">
          <span class="wf-card-icon-wrap row items-center justify-center">
            <q-icon name="ph ph-package" size="15px" />
          </span>
          <span class="wf-card-title">Dropship Courier COD</span>
        </div>
        <span class="wf-cash-count-pill">
          {{ DROPSHIP_COURIER_SUMMARY.totalParcels }} parcels
        </span>
      </header>

      <div class="wf-cash-hero-num">{{ DROPSHIP_COURIER_SUMMARY.totalCod }}</div>

      <div class="wf-cash-type-list">
        <div
          v-for="item in DROPSHIP_COURIER_SUMMARY.breakdown"
          :key="item.key"
          class="wf-cash-type-row row items-center justify-between no-wrap"
        >
          <div class="row items-center q-gutter-x-xs no-wrap">
            <span class="wf-chip-dot" :class="`wf-dot--${item.tone}`" />
            <span class="wf-cash-type-label">{{ item.label }}</span>
          </div>
          <span class="wf-cash-type-val">{{ item.amount }}</span>
        </div>
      </div>
    </section>

    <!-- Per-Courier COD Cards -->
    <section
      v-for="courier in DROPSHIP_COURIER_CARDS"
      :key="courier.id"
      class="wf-bento-card wf-account-card"
    >
      <header class="wf-card-header row items-center justify-between no-wrap">
        <div class="row items-center q-gutter-x-sm min-width-0 no-wrap">
          <span class="wf-card-icon-wrap row items-center justify-center">
            <q-icon name="ph ph-moped" size="15px" />
          </span>
          <div class="min-width-0">
            <div class="wf-card-title ellipsis">{{ courier.courier }}</div>
            <div class="wf-account-sub ellipsis">{{ courier.subtitle }}</div>
          </div>
        </div>
        <span class="wf-bill-tag" :class="`wf-chip--${courier.tone}`">
          {{ courier.statusLabel }}
        </span>
      </header>

      <div class="row items-end justify-between q-mt-auto no-wrap">
        <div class="wf-account-balance">{{ courier.amount }}</div>
        <button type="button" class="wf-card-cta row items-center q-gutter-x-xs">
          <span>Settle</span>
          <q-icon name="ph ph-arrow-right" size="13px" />
        </button>
      </div>
    </section>

    <!-- Dropshipper Margin Due List Card -->
    <section class="wf-bento-card">
      <header class="wf-card-header row items-center q-gutter-x-sm no-wrap">
        <span class="wf-card-icon-wrap row items-center justify-center">
          <q-icon name="ph ph-users" size="15px" />
        </span>
        <span class="wf-card-title">Dropshipper Margin Due</span>
      </header>

      <div class="wf-card-body">
        <div class="wf-person-list">
          <div
            v-for="row in DROPSHIPPER_COURIER_PAYABLES"
            :key="row.id"
            class="wf-person-row"
          >
            <div class="row items-center justify-between no-wrap q-gutter-x-xs">
              <div class="row items-center q-gutter-x-xs min-width-0 no-wrap">
                <span class="wf-chip-dot" :class="`wf-dot--${row.tone}`" />
                <span class="wf-person-name ellipsis">{{ row.person }}</span>
              </div>
              <span class="wf-bill-tag" :class="`wf-chip--${row.tone}`">
                {{ row.statusLabel }}
              </span>
            </div>
            <div class="wf-person-due">Due {{ row.dueAmount }}</div>
          </div>
        </div>

        <div class="wf-right-col column items-end justify-between">
          <div class="wf-attention-top column items-end">
            <div class="wf-attention-num">3</div>
            <div class="wf-attention-label">Dropshippers</div>
            <div class="wf-attention-amount">৳ 24,800</div>
          </div>

          <button type="button" class="wf-card-cta row items-center q-gutter-x-xs">
            <span>View all</span>
            <q-icon name="ph ph-arrow-right" size="13px" />
          </button>
        </div>
      </div>
    </section>
  </div>

  <!-- Tab 2: Tenant Cash Total across Accounts -->
  <div v-else class="wf-bento-grid">
    <!-- Total Cash Hero Card -->
    <section class="wf-bento-card wf-cash-total-card">
      <header class="wf-card-header row items-center justify-between no-wrap">
        <div class="row items-center q-gutter-x-sm no-wrap">
          <span class="wf-card-icon-wrap row items-center justify-center">
            <q-icon name="ph ph-vault" size="15px" />
          </span>
          <span class="wf-card-title">Total Tenant Cash</span>
        </div>
        <span class="wf-cash-count-pill">
          {{ TENANT_CASH_SUMMARY.accountCount }} accounts
        </span>
      </header>

      <div class="wf-cash-hero-num">{{ TENANT_CASH_SUMMARY.totalBalance }}</div>

      <div class="wf-cash-type-list">
        <div
          v-for="item in TENANT_CASH_SUMMARY.byType"
          :key="item.key"
          class="wf-cash-type-row row items-center justify-between no-wrap"
        >
          <div class="row items-center q-gutter-x-xs no-wrap">
            <span class="wf-chip-dot" :class="`wf-dot--${item.tone}`" />
            <span class="wf-cash-type-label">{{ item.label }}</span>
          </div>
          <span class="wf-cash-type-val">{{ item.amount }}</span>
        </div>
      </div>
    </section>

    <!-- Individual Account Cards -->
    <section
      v-for="account in TENANT_CASH_ACCOUNTS"
      :key="account.id"
      class="wf-bento-card wf-account-card"
    >
      <header class="wf-card-header row items-center justify-between no-wrap">
        <div class="row items-center q-gutter-x-sm min-width-0 no-wrap">
          <span class="wf-card-icon-wrap row items-center justify-center">
            <q-icon :name="accountIcon(account.accountType)" size="15px" />
          </span>
          <div class="min-width-0">
            <div class="wf-card-title ellipsis">{{ account.name }}</div>
            <div class="wf-account-sub ellipsis">{{ account.subtitle }}</div>
          </div>
        </div>
        <span class="wf-bill-tag" :class="`wf-chip--${account.tone}`">
          {{ account.accountType }}
        </span>
      </header>

      <div class="row items-end justify-between q-mt-auto no-wrap">
        <div class="wf-account-balance">{{ account.balance }}</div>
        <button type="button" class="wf-card-cta row items-center q-gutter-x-xs">
          <span>Ledger</span>
          <q-icon name="ph ph-arrow-right" size="13px" />
        </button>
      </div>
    </section>
  </div>
  </div>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import { useRouter } from 'vue-router';
import TfCraftTabs, { type TfCraftTab } from 'src/components/ui/TfCraftTabs.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { canAccessModule } from 'src/modules/workspace/submodules/navigation/modulePermissions';
import { useCollectionLogDashboardQuery } from 'src/modules/finance/submodules/bills_pays/composables/useCollectionLogDashboardQuery';
import { useUnpaidBillsDashboardQuery } from 'src/modules/finance/submodules/bills_pays/composables/useUnpaidBillsDashboardQuery';
import { useShopOrdersDashboardQuery } from 'src/modules/shop_order/composables/useShopOrdersDashboardQuery';
import { useDropshipOrdersDashboardQuery } from 'src/modules/shop_order/composables/useDropshipOrdersDashboardQuery';
import { useShipmentsDashboardQuery } from 'src/modules/procurement_stock/composables/useShipmentsDashboardQuery';
import { useUnsoldStockDashboardQuery } from 'src/modules/procurement_stock/composables/useUnsoldStockDashboardQuery';
import { useProxyPurchaseDashboardQuery } from 'src/modules/proxy_purchase/composables/useProxyPurchaseDashboardQuery';
import { useTasksDashboardQuery } from 'src/modules/tasks/composables/useTasksDashboardQuery';
import {
  formatDashboardCount,
  formatDashboardMoneyFull,
} from '../utils/formatDashboardMetric';
import { useAppDashboardRoutes } from '../composables/useAppDashboardRoutes';
import {
  DASHBOARD_BENTO_CARDS,
  DROPSHIP_COURIER_CARDS,
  DROPSHIP_COURIER_SUMMARY,
  DROPSHIPPER_COURIER_PAYABLES,
  TENANT_CASH_ACCOUNTS,
  TENANT_CASH_SUMMARY,
  type BentoCardMock,
  type BentoChipItem,
  type TenantCashAccountMock,
} from '../data/layoutWireframeMock';

const router = useRouter();
const authStore = useAuthStore();
const appRoutes = useAppDashboardRoutes();

const activeTenantId = computed(() => authStore.selectedTenant?.id ?? 0);
const booksTenantId = computed(
  () => authStore.selectedTenant?.parent_id ?? authStore.selectedTenant?.id ?? 0,
);

const canViewCollectionLog = computed(() =>
  canAccessModule({
    scope: authStore.scope,
    tenantId: authStore.tenantId,
    customerGroupId: authStore.customerGroupId,
    role: authStore.matchedRole,
    moduleKey: 'payments',
    activeModuleKeys: authStore.activeModuleKeys,
    action: 'view',
    effectiveGrants: authStore.access?.effectiveGrants,
    isAdmin: authStore.access?.isAdmin,
  }),
);

const canViewShopOrders = computed(() =>
  canAccessModule({
    scope: authStore.scope,
    tenantId: authStore.tenantId,
    customerGroupId: authStore.customerGroupId,
    role: authStore.matchedRole,
    moduleKey: 'shop_order_mgmt',
    activeModuleKeys: authStore.activeModuleKeys,
    action: 'view',
    effectiveGrants: authStore.access?.effectiveGrants,
    isAdmin: authStore.access?.isAdmin,
  }),
);

const canViewShipments = computed(() =>
  canAccessModule({
    scope: authStore.scope,
    tenantId: authStore.tenantId,
    customerGroupId: authStore.customerGroupId,
    role: authStore.matchedRole,
    moduleKey: 'global_shipment',
    activeModuleKeys: authStore.activeModuleKeys,
    action: 'view',
    effectiveGrants: authStore.access?.effectiveGrants,
    isAdmin: authStore.access?.isAdmin,
  }),
);

const canViewBills = computed(() =>
  canAccessModule({
    scope: authStore.scope,
    tenantId: authStore.tenantId,
    customerGroupId: authStore.customerGroupId,
    role: authStore.matchedRole,
    moduleKey: 'global_invoice',
    activeModuleKeys: authStore.activeModuleKeys,
    action: 'view',
    effectiveGrants: authStore.access?.effectiveGrants,
    isAdmin: authStore.access?.isAdmin,
  }),
);

const canViewProxyPurchase = computed(() =>
  canAccessModule({
    scope: authStore.scope,
    tenantId: authStore.tenantId,
    customerGroupId: authStore.customerGroupId,
    role: authStore.matchedRole,
    moduleKey: 'proxy_purchase',
    activeModuleKeys: authStore.activeModuleKeys,
    action: 'view',
    effectiveGrants: authStore.access?.effectiveGrants,
    isAdmin: authStore.access?.isAdmin,
  }),
);

const canViewGlobalStock = computed(() =>
  canAccessModule({
    scope: authStore.scope,
    tenantId: authStore.tenantId,
    customerGroupId: authStore.customerGroupId,
    role: authStore.matchedRole,
    moduleKey: 'global_stock',
    activeModuleKeys: authStore.activeModuleKeys,
    action: 'view',
    effectiveGrants: authStore.access?.effectiveGrants,
    isAdmin: authStore.access?.isAdmin,
  }),
);

const canViewTasks = computed(
  () => authStore.scope === 'app' && activeTenantId.value > 0,
);

const {
  data: collectionLogSummary,
  isPending: isCollectionLogPending,
} = useCollectionLogDashboardQuery(booksTenantId, canViewCollectionLog);

const {
  data: ordersSummary,
  isPending: isOrdersPending,
} = useShopOrdersDashboardQuery(activeTenantId, canViewShopOrders);

const {
  data: dropshipOrdersSummary,
  isPending: isDropshipOrdersPending,
} = useDropshipOrdersDashboardQuery(activeTenantId, canViewShopOrders);

const {
  data: shipmentsSummary,
  isPending: isShipmentsPending,
} = useShipmentsDashboardQuery(booksTenantId, canViewShipments);

const {
  data: unpaidBillsSummary,
  isPending: isUnpaidBillsPending,
} = useUnpaidBillsDashboardQuery(booksTenantId, canViewBills);

const {
  data: proxyPurchaseSummary,
  isPending: isProxyPurchasePending,
} = useProxyPurchaseDashboardQuery(activeTenantId, canViewProxyPurchase);

const {
  data: unsoldStockSummary,
  isPending: isUnsoldStockPending,
} = useUnsoldStockDashboardQuery(booksTenantId, canViewGlobalStock);

const {
  data: tasksSummary,
  isPending: isTasksPending,
} = useTasksDashboardQuery(activeTenantId, canViewTasks);

const isCollectionLogLoading = computed(
  () => canViewCollectionLog.value && booksTenantId.value > 0 && isCollectionLogPending.value,
);

const isOrdersLoading = computed(
  () => canViewShopOrders.value && activeTenantId.value > 0 && isOrdersPending.value,
);

const isDropshipOrdersLoading = computed(
  () => canViewShopOrders.value && activeTenantId.value > 0 && isDropshipOrdersPending.value,
);

const isShipmentsLoading = computed(
  () => canViewShipments.value && booksTenantId.value > 0 && isShipmentsPending.value,
);

const isUnpaidBillsLoading = computed(
  () => canViewBills.value && booksTenantId.value > 0 && isUnpaidBillsPending.value,
);

const isProxyPurchaseLoading = computed(
  () => canViewProxyPurchase.value && activeTenantId.value > 0 && isProxyPurchasePending.value,
);

const isUnsoldStockLoading = computed(
  () => canViewGlobalStock.value && booksTenantId.value > 0 && isUnsoldStockPending.value,
);

const isTasksLoading = computed(
  () => canViewTasks.value && isTasksPending.value,
);

const orderVendorRows = computed(() => ordersSummary.value?.by_vendor ?? []);

const bentoCards = computed<readonly BentoCardMock[]>(() => {
  const clSummary = collectionLogSummary.value;
  const ordSummary = ordersSummary.value;
  const dropSummary = dropshipOrdersSummary.value;
  const shipSummary = shipmentsSummary.value;
  const unpaidSummary = unpaidBillsSummary.value;
  const ppSummary = proxyPurchaseSummary.value;
  const stockSummary = unsoldStockSummary.value;
  const tSummary = tasksSummary.value;
  return DASHBOARD_BENTO_CARDS.map((card) => {
    if (card.id === 'collection_log') {
      const countByKey: Record<string, number> = {
        overdue: clSummary?.overdue ?? 0,
        yesterday: clSummary?.yesterday ?? 0,
        today: clSummary?.today ?? 0,
        tomorrow: clSummary?.tomorrow ?? 0,
      };
      return {
        ...card,
        chips: card.chips.map((chip) => ({
          ...chip,
          count: countByKey[chip.key] ?? 0,
        })),
      };
    }
    if (card.id === 'orders') {
      const countByKey: Record<string, number> = {
        submitted: ordSummary?.submitted ?? 0,
        countered: ordSummary?.countered ?? 0,
        confirmed: ordSummary?.confirmed ?? 0,
        priced: ordSummary?.priced ?? 0,
        final_offered: ordSummary?.final_offered ?? 0,
      };
      return {
        ...card,
        attentionTotal: ordSummary?.attention_total ?? 0,
        subNote: `+${ordSummary?.with_customer_total ?? 0} with customer`,
        chips: card.chips.map((chip) => ({
          ...chip,
          count: countByKey[chip.key] ?? 0,
        })),
      };
    }
    if (card.id === 'dropship_orders') {
      const countByKey: Record<string, number> = {
        confirmed: dropSummary?.confirmed ?? 0,
        processing: dropSummary?.processing ?? 0,
        ready_for_pickup: dropSummary?.ready_for_pickup ?? 0,
        shipped: dropSummary?.shipped ?? 0,
        delivered: dropSummary?.delivered ?? 0,
        returned: dropSummary?.returned ?? 0,
      };
      return {
        ...card,
        attentionTotal: dropSummary?.in_pipeline_total ?? 0,
        subNote: `+${dropSummary?.awaiting_payout_total ?? 0} awaiting payout`,
        chips: card.chips.map((chip) => ({
          ...chip,
          count: countByKey[chip.key] ?? 0,
        })),
      };
    }
    if (card.id === 'shipments') {
      const countByKey: Record<string, number> = {
        draft: shipSummary?.draft ?? 0,
        in_transit: shipSummary?.in_transit ?? 0,
      };
      return {
        ...card,
        attentionTotal: shipSummary?.total ?? 0,
        chips: card.chips.map((chip) => ({
          ...chip,
          count: countByKey[chip.key] ?? 0,
        })),
      };
    }
    if (card.id === 'ar_bills_unpaid' || card.id === 'ap_bills_unpaid') {
      const side = card.id === 'ar_bills_unpaid' ? unpaidSummary?.ar : unpaidSummary?.ap;
      return {
        ...card,
        attentionTotal: side?.total_count ?? 0,
        subNote: formatDashboardMoneyFull(side?.total_due ?? 0),
        personRows: (side?.rows ?? []).map((row) => ({
          id: String(row.id),
          person: row.person,
          statusLabel: row.status === 'partial' ? 'Partially paid' : 'Full due',
          dueAmount: formatDashboardMoneyFull(row.due_amount),
          tone: row.status === 'partial' ? 'info' : 'error',
        })),
      };
    }
    if (card.id === 'proxy_purchase') {
      const countByKey: Record<string, number> = {
        requests: ppSummary?.requests ?? 0,
        in_flight: ppSummary?.in_flight ?? 0,
      };
      return {
        ...card,
        attentionTotal: ppSummary?.total ?? 0,
        chips: card.chips.map((chip) => ({
          ...chip,
          count: countByKey[chip.key] ?? 0,
        })),
      };
    }
    if (card.id === 'unsold_stock') {
      return {
        ...card,
        attentionTotal: formatDashboardCount(stockSummary?.total_qty ?? 0),
        subNote: `${formatDashboardMoneyFull(stockSummary?.total_value_bdt ?? 0)} value`,
        chips: [
          {
            key: 'available',
            label: 'Available',
            count: stockSummary?.available_qty ?? 0,
            tone: 'success',
            group: 'primary',
          },
          {
            key: 'held',
            label: 'Held',
            count: stockSummary?.held_qty ?? 0,
            tone: 'warning',
            group: 'primary',
          },
          {
            key: 'unsellable',
            label: 'Unsellable',
            count: stockSummary?.unsellable_qty ?? 0,
            tone: 'info',
            group: 'primary',
          },
        ],
      };
    }
    if (card.id === 'tasks') {
      const countByKey: Record<string, number> = {
        overdue: tSummary?.overdue ?? 0,
        due_today: tSummary?.due_today ?? 0,
        in_progress: tSummary?.in_progress ?? 0,
      };
      return {
        ...card,
        attentionTotal: tSummary?.open_total ?? 0,
        chips: card.chips.map((chip) => ({
          ...chip,
          count: countByKey[chip.key] ?? 0,
        })),
      };
    }
    return card;
  });
});

function onStateCardTileClick(cardId: string) {
  if (cardId === 'collection_log' && canViewCollectionLog.value) {
    void router.push(appRoutes.collectionLogs());
  }
}

function onStateCardViewAll(cardId: string) {
  if (cardId === 'collection_log' && canViewCollectionLog.value) {
    void router.push(appRoutes.collectionLogs());
  }
}

function onTotalCardViewAll(cardId: string) {
  if (!canViewShopOrders.value) return;
  if (cardId === 'orders') {
    void router.push(appRoutes.shopOrders());
  } else if (cardId === 'dropship_orders') {
    void router.push(appRoutes.shopOrdersDropship());
  }
}

function onShipmentsViewAll() {
  if (!canViewShipments.value) return;
  void router.push(appRoutes.procurementShipmentList());
}

function onUnpaidBillsViewAll(cardId: string) {
  if (!canViewBills.value) return;
  if (cardId === 'ar_bills_unpaid' || cardId === 'ap_bills_unpaid') {
    void router.push(appRoutes.bills());
  }
}

function onUnpaidBillRowClick(cardId: string, billId: string) {
  if (!canViewBills.value) return;
  if ((cardId === 'ar_bills_unpaid' || cardId === 'ap_bills_unpaid') && Number(billId) > 0) {
    void router.push(appRoutes.billDetail(billId));
  }
}

function onProxyPurchaseViewAll() {
  if (!canViewProxyPurchase.value) return;
  void router.push(appRoutes.proxyPurchaseHome());
}

function onUnsoldStockViewAll() {
  if (!canViewGlobalStock.value) return;
  void router.push(appRoutes.procurementStockList());
}

function onTasksViewAll() {
  if (!canViewTasks.value) return;
  void router.push(appRoutes.tasks());
}

function stockRingSegments(card: BentoCardMock) {
  const circumference = 2 * Math.PI * 24;
  const chips = primaryChips(card);
  const total = chips.reduce((sum, c) => sum + Math.max(0, c.count), 0);
  if (total <= 0) return [];
  let offset = 0;
  return chips
    .filter((c) => c.count > 0)
    .map((c) => {
      const len = (c.count / total) * circumference;
      const seg = {
        key: c.key,
        tone: c.tone,
        dashArray: `${len.toFixed(1)} ${Math.ceil(circumference)}`,
        dashOffset: (-offset).toFixed(1),
      };
      offset += len;
      return seg;
    });
}

const activeTab = ref<'ops' | 'cash' | 'courier'>('ops');

const dashboardTabs: readonly TfCraftTab[] = [
  { name: 'ops', label: 'Operations', icon: 'ph ph-squares-four' },
  {
    name: 'cash',
    label: 'Cash & Accounts',
    icon: 'ph ph-vault',
    count: TENANT_CASH_SUMMARY.accountCount,
  },
  {
    name: 'courier',
    label: 'Dropship Courier',
    icon: 'ph ph-moped',
    count: DROPSHIP_COURIER_SUMMARY.totalParcels,
  },
];

function accountIcon(type: TenantCashAccountMock['accountType']): string {
  if (type === 'Bank') return 'ph ph-bank';
  if (type === 'MFS') return 'ph ph-device-mobile';
  return 'ph ph-money';
}

function primaryChips(card: BentoCardMock): readonly BentoChipItem[] {
  return card.chips.filter((c) => c.group === 'primary');
}

function secondaryChips(card: BentoCardMock): readonly BentoChipItem[] {
  return card.chips.filter((c) => c.group === 'secondary');
}
</script>

<style scoped>
.wf-dashboard-wrap {
  width: 100%;
  display: flex;
  flex-direction: column;
  gap: 14px;
}

.wf-bento-grid {
  width: 100%;
  display: grid;
  grid-template-columns: repeat(12, minmax(0, 1fr));
  grid-auto-flow: dense;
  align-items: stretch;
  gap: 16px;
}

.wf-bento-card {
  grid-column: span 4;
  position: relative;
  display: flex;
  flex-direction: column;
  gap: 14px;
  padding: 18px 20px 20px;
  border-radius: 18px;
  border: 1px solid color-mix(in srgb, var(--tf-neutral-border) 75%, transparent);
  background: var(--tf-neutral-surface);
  box-shadow:
    0 1px 2px rgb(15 23 42 / 0.03),
    0 8px 24px -12px rgb(15 23 42 / 0.08);
  overflow: hidden;
}

.wf-bento-card--span-3 {
  grid-column: span 3;
}

.wf-bento-card--span-4 {
  grid-column: span 4;
}

.wf-bento-card--span-5 {
  grid-column: span 5;
}

.wf-bento-card--span-6 {
  grid-column: span 6;
}

.wf-bento-card--tall {
  grid-row: span 2;
  height: 100%;
  gap: 16px;
}

.wf-bento-card::after {
  content: '';
  position: absolute;
  top: -40px;
  right: -40px;
  width: 180px;
  height: 180px;
  border-radius: 999px;
  background: radial-gradient(
    circle,
    rgb(var(--tf-theme-primary-rgb, 59 130 246) / 0.08) 0%,
    transparent 70%
  );
  pointer-events: none;
}

.wf-card-icon-wrap {
  width: 28px;
  height: 28px;
  border-radius: 8px;
  background: color-mix(in srgb, var(--tf-neutral-canvas) 85%, var(--tf-neutral-border));
  color: var(--tf-neutral-ink);
}

.wf-card-title {
  font-size: 14.5px;
  font-weight: 700;
  letter-spacing: -0.015em;
  color: var(--tf-neutral-ink);
}

/* Collection Log 1-column state tiles */
.wf-collection-grid {
  flex: 1;
  display: grid;
  grid-template-columns: 1fr;
  grid-auto-rows: 1fr;
  gap: 10px;
}

.wf-collection-tile {
  padding: 10px 14px;
  border: none;
  border-radius: 14px;
  text-align: left;
  cursor: pointer;
  transition: transform 0.14s ease, filter 0.15s ease;
}

.wf-collection-tile:hover {
  transform: translateY(-2px);
  filter: brightness(0.97);
}

.wf-tile--error {
  background: var(--tf-error-soft);
}

.wf-tile--warning {
  background: var(--tf-warning-soft);
}

.wf-tile--info {
  background: var(--tf-info-soft, var(--tf-theme-primary-soft));
}

.wf-tile--neutral {
  background: color-mix(in srgb, var(--tf-neutral-canvas) 85%, transparent);
}

.wf-collection-svg {
  width: 68px;
  height: 58px;
  flex-shrink: 0;
}

.wf-svg-sheet-back {
  fill: color-mix(in srgb, var(--tf-neutral-border) 45%, transparent);
}

.wf-svg-sheet {
  fill: var(--tf-neutral-surface);
  stroke: var(--tf-neutral-border);
  stroke-width: 1.2;
}

.wf-svg-header--error {
  fill: var(--tf-error-soft);
}

.wf-svg-header--warning {
  fill: var(--tf-warning-soft);
}

.wf-svg-header--info {
  fill: var(--tf-info-soft, var(--tf-theme-primary-soft));
}

.wf-svg-header--neutral {
  fill: color-mix(in srgb, var(--tf-neutral-border) 45%, transparent);
}

.wf-svg-ring {
  fill: var(--tf-neutral-muted);
  opacity: 0.6;
}

.wf-svg-line {
  fill: var(--tf-neutral-ink);
  opacity: 0.75;
}

.wf-svg-line-muted {
  fill: var(--tf-neutral-muted);
  opacity: 0.35;
}

.wf-svg-badge--error {
  fill: var(--q-negative, #ef4444);
}

.wf-svg-badge--warning {
  fill: var(--q-warning, #f59e0b);
}

.wf-svg-badge--info {
  fill: var(--q-info, #3b82f6);
}

.wf-svg-badge--neutral {
  fill: var(--tf-neutral-muted);
}

.wf-collection-tile--compact {
  padding: 9px 12px;
}

.wf-tile-num--sm {
  font-size: 24px;
  padding-left: 8px;
}

.wf-ship-state-svg {
  width: 56px;
  height: 38px;
  flex-shrink: 0;
}

.wf-container-draft-body {
  fill: var(--tf-neutral-surface);
  stroke: var(--q-warning, #f59e0b);
  stroke-width: 1.5;
  stroke-dasharray: 3.5 2.5;
}

.wf-container-draft-rib {
  stroke: var(--q-warning, #f59e0b);
  opacity: 0.45;
}

.wf-container-post-muted {
  fill: var(--tf-neutral-muted);
  opacity: 0.5;
}

.wf-container-transit-body {
  fill: var(--q-info, #3b82f6);
  opacity: 0.16;
  stroke: var(--q-info, #3b82f6);
  stroke-width: 1.5;
}

.wf-container-transit-rib {
  stroke: var(--q-info, #3b82f6);
  opacity: 0.65;
}

.wf-container-post {
  fill: var(--tf-neutral-ink);
  opacity: 0.8;
}

.wf-container-motion {
  stroke: var(--q-info, #3b82f6);
  opacity: 0.55;
}

.wf-tile-num {
  font-family: var(--tf-font-mono);
  font-variant-numeric: tabular-nums;
  font-size: 34px;
  font-weight: 800;
  line-height: 0.95;
  letter-spacing: -0.04em;
  color: var(--tf-neutral-ink);
}

.wf-tile-name {
  font-size: 13.5px;
  font-weight: 600;
  color: var(--tf-neutral-ink);
}

/* Unpaid AR Bills person list */
.wf-person-list {
  display: flex;
  flex-direction: column;
  gap: 2px;
  min-width: 0;
}

.wf-person-row {
  padding: 5px 8px;
  margin: 0 -8px;
  border-radius: 8px;
  cursor: pointer;
  transition: background-color 0.15s ease;
}

.wf-person-row:hover {
  background: color-mix(in srgb, var(--tf-neutral-canvas) 80%, transparent);
}

.wf-person-name {
  font-size: 12.5px;
  font-weight: 600;
  line-height: 1.25;
  color: var(--tf-neutral-ink);
}

.wf-bill-tag {
  font-size: 10.5px;
  font-weight: 600;
  padding: 1px 7px;
  border-radius: 999px;
  color: var(--tf-neutral-ink);
  white-space: nowrap;
  flex-shrink: 0;
}

.wf-person-due {
  margin-top: 2px;
  padding-left: 12px;
  font-family: var(--tf-font-mono);
  font-variant-numeric: tabular-nums;
  font-size: 12px;
  font-weight: 700;
  color: var(--tf-neutral-muted);
}

.wf-attention-amount {
  margin-top: 6px;
  font-family: var(--tf-font-mono);
  font-variant-numeric: tabular-nums;
  font-size: 15px;
  font-weight: 800;
  color: var(--tf-neutral-ink);
}

/* Alternative card styles (Proxy Purchase, Unsold Stock, Tasks) */
.wf-alt-body {
  flex: 1;
  display: flex;
  flex-direction: column;
  justify-content: space-between;
  gap: 14px;
}

.wf-alt-hero-num {
  font-family: var(--tf-font-mono);
  font-variant-numeric: tabular-nums;
  font-size: 38px;
  font-weight: 800;
  line-height: 0.95;
  letter-spacing: -0.04em;
  color: var(--tf-neutral-ink);
}

.wf-seg-track {
  display: flex;
  gap: 4px;
  height: 10px;
  border-radius: 999px;
  overflow: hidden;
}

.wf-seg-fill {
  height: 100%;
  border-radius: 999px;
}

.wf-fill--warning {
  background: var(--q-warning, #f59e0b);
}

.wf-fill--info {
  background: var(--q-info, #3b82f6);
}

.wf-fill--error {
  background: var(--q-negative, #ef4444);
}

.wf-fill--success {
  background: var(--q-positive, #10b981);
}

.wf-split-cols {
  display: grid;
  grid-template-columns: repeat(2, minmax(0, 1fr));
  gap: 12px;
}

.wf-split-stat {
  display: flex;
  flex-direction: column;
  gap: 2px;
}

.wf-split-stat-label {
  font-size: 12px;
  font-weight: 500;
  color: var(--tf-neutral-muted);
}

.wf-split-stat-num {
  font-family: var(--tf-font-mono);
  font-variant-numeric: tabular-nums;
  font-size: 22px;
  font-weight: 800;
  color: var(--tf-neutral-ink);
}

/* Unsold Stock ring */
.wf-stock-ring-svg {
  width: 64px;
  height: 64px;
  transform: rotate(-90deg);
  flex-shrink: 0;
}

.wf-ring-track {
  fill: none;
  stroke: color-mix(in srgb, var(--tf-neutral-border) 50%, transparent);
  stroke-width: 7;
}

.wf-ring-seg {
  fill: none;
  stroke-width: 7;
  stroke-linecap: round;
}

.wf-ring--success {
  stroke: var(--q-positive, #10b981);
}

.wf-ring--info {
  stroke: var(--q-info, #3b82f6);
}

.wf-ring--warning {
  stroke: var(--q-warning, #f59e0b);
}

.wf-stock-val {
  margin-top: 3px;
  font-family: var(--tf-font-mono);
  font-size: 12px;
  font-weight: 700;
  color: var(--tf-neutral-muted);
}

.wf-stock-cols {
  display: grid;
  grid-template-columns: repeat(3, minmax(0, 1fr));
  gap: 10px;
}

.wf-stock-col {
  display: flex;
  flex-direction: column;
  gap: 2px;
  min-width: 0;
}

.wf-stock-col-num {
  font-family: var(--tf-font-mono);
  font-variant-numeric: tabular-nums;
  font-size: 16px;
  font-weight: 800;
  color: var(--tf-neutral-ink);
}

/* Tasks horizontal bar meters */
.wf-task-bars {
  display: flex;
  flex-direction: column;
  gap: 9px;
}

.wf-task-bar-row {
  display: grid;
  grid-template-columns: 82px minmax(0, 1fr) 26px;
  align-items: center;
  gap: 10px;
}

.wf-task-bar-label {
  font-size: 12px;
  font-weight: 500;
  color: var(--tf-neutral-ink);
}

.wf-task-track {
  height: 8px;
  border-radius: 999px;
  background: color-mix(in srgb, var(--tf-neutral-canvas) 90%, var(--tf-neutral-border));
  overflow: hidden;
}

.wf-task-fill {
  height: 100%;
  border-radius: 999px;
}

.wf-task-bar-num {
  font-family: var(--tf-font-mono);
  font-variant-numeric: tabular-nums;
  font-size: 13px;
  font-weight: 700;
  text-align: right;
  color: var(--tf-neutral-ink);
}

/* Orders layout */
.wf-card-body {
  flex: 1;
  display: grid;
  grid-template-columns: minmax(0, 1fr) auto;
  gap: 16px;
  align-items: stretch;
}

.wf-state-col {
  display: flex;
  flex-direction: column;
  gap: 12px;
  min-width: 0;
}

.wf-chip-wrap {
  display: flex;
  flex-direction: column;
  align-items: flex-start;
  gap: 6px;
}

.wf-status-chip {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  padding: 5px 10px;
  border-radius: 999px;
  font-size: 12px;
  line-height: 1.2;
  white-space: nowrap;
  flex-shrink: 0;
  color: var(--tf-neutral-ink);
  cursor: pointer;
  transition: transform 0.12s ease, filter 0.15s ease;
}

.wf-status-chip:hover {
  transform: translateY(-1px);
  filter: brightness(0.97);
}

.wf-status-chip--quiet {
  padding: 3px 9px;
  font-size: 11.5px;
  background: color-mix(in srgb, var(--tf-neutral-canvas) 75%, transparent);
  color: var(--tf-neutral-muted);
}

.wf-chip--warning {
  background: var(--tf-warning-soft);
}

.wf-chip--error {
  background: var(--tf-error-soft);
}

.wf-chip--info {
  background: var(--tf-info-soft, var(--tf-theme-primary-soft));
}

.wf-chip--success {
  background: var(--tf-success-soft, var(--tf-status-progress-soft));
}

.wf-mini--error {
  color: var(--q-negative, #ef4444);
}

.wf-mini--warning {
  color: var(--q-warning, #f59e0b);
}

.wf-mini--info {
  color: var(--q-info, #3b82f6);
}

.wf-mini--neutral {
  color: var(--tf-neutral-muted);
}

.wf-chip-dot {
  width: 6px;
  height: 6px;
  border-radius: 999px;
  flex-shrink: 0;
}

.wf-dot--warning {
  background: var(--q-warning, #f59e0b);
}

.wf-dot--error {
  background: var(--q-negative, #ef4444);
}

.wf-dot--info {
  background: var(--q-info, #3b82f6);
}

.wf-dot--success {
  background: var(--q-positive, #10b981);
}

.wf-chip-label {
  font-weight: 500;
}

.wf-chip-count {
  font-family: var(--tf-font-mono);
  font-variant-numeric: tabular-nums;
  font-weight: 700;
}

.wf-secondary-line {
  flex-wrap: wrap;
  row-gap: 6px;
  font-size: 11.5px;
  color: var(--tf-neutral-muted);
}

.wf-secondary-prefix {
  font-weight: 600;
  opacity: 0.85;
}

.wf-right-col {
  padding-left: 8px;
  text-align: right;
  position: relative;
  z-index: 1;
}

.wf-attention-num {
  font-family: var(--tf-font-mono);
  font-variant-numeric: tabular-nums;
  font-size: 56px;
  font-weight: 800;
  line-height: 0.9;
  letter-spacing: -0.05em;
  color: var(--tf-neutral-ink);
}

.wf-attention-label {
  margin-top: 8px;
  font-size: 11.5px;
  font-weight: 700;
  letter-spacing: 0.04em;
  text-transform: uppercase;
  color: var(--tf-neutral-muted);
}

.wf-attention-sub {
  margin-top: 3px;
  font-size: 11.5px;
  font-weight: 500;
  color: var(--tf-neutral-muted);
  opacity: 0.85;
}

.wf-card-cta {
  padding: 5px 10px;
  border: none;
  border-radius: 999px;
  background: color-mix(in srgb, var(--tf-neutral-canvas) 80%, transparent);
  font-size: 12px;
  font-weight: 600;
  color: var(--tf-neutral-ink);
  cursor: pointer;
  transition: background-color 0.15s ease, transform 0.12s ease;
}

.wf-card-cta:hover {
  background: color-mix(in srgb, var(--tf-neutral-canvas) 55%, var(--tf-neutral-border));
  transform: translateX(1px);
}

/* Tenant Cash & Accounts tab */
.wf-cash-total-card {
  grid-row: span 2;
  justify-content: space-between;
}

.wf-cash-count-pill {
  font-size: 11px;
  font-weight: 600;
  padding: 2px 8px;
  border-radius: 999px;
  background: color-mix(in srgb, var(--tf-neutral-canvas) 80%, transparent);
  color: var(--tf-neutral-muted);
}

.wf-cash-hero-num {
  font-family: var(--tf-font-mono);
  font-variant-numeric: tabular-nums;
  font-size: 36px;
  font-weight: 800;
  letter-spacing: -0.04em;
  line-height: 1.05;
  color: var(--tf-neutral-ink);
}

.wf-cash-type-list {
  display: flex;
  flex-direction: column;
  gap: 8px;
}

.wf-cash-type-row {
  font-size: 12.5px;
}

.wf-cash-type-label {
  font-weight: 500;
  color: var(--tf-neutral-muted);
}

.wf-cash-type-val {
  font-family: var(--tf-font-mono);
  font-variant-numeric: tabular-nums;
  font-weight: 700;
  color: var(--tf-neutral-ink);
}

.wf-account-card {
  min-height: 132px;
}

.wf-account-sub {
  font-size: 11.5px;
  color: var(--tf-neutral-muted);
}

.wf-account-balance {
  font-family: var(--tf-font-mono);
  font-variant-numeric: tabular-nums;
  font-size: 24px;
  font-weight: 800;
  letter-spacing: -0.03em;
  color: var(--tf-neutral-ink);
}

.wf-order-vendor-list {
  display: flex;
  flex-direction: column;
  gap: 5px;
  margin-top: 6px;
  padding-top: 8px;
  border-top: 1px dashed color-mix(in srgb, var(--tf-neutral-border) 70%, transparent);
  max-height: 112px;
  overflow-y: auto;
}

.wf-order-vendor-row {
  font-size: 11.5px;
  line-height: 1.25;
}

.wf-order-vendor-name {
  font-weight: 600;
  color: var(--tf-neutral-ink);
}

.wf-vendor-pill {
  padding: 2px 6px;
  border-radius: 6px;
  font-family: var(--tf-font-mono);
  font-variant-numeric: tabular-nums;
  font-size: 10.5px;
  font-weight: 700;
  white-space: nowrap;
}

@media (max-width: 1024px) {
  .wf-bento-card {
    grid-column: span 6;
  }
}

@media (max-width: 640px) {
  .wf-bento-card {
    grid-column: span 12;
  }
}

@media (max-width: 560px) {
  .wf-card-body {
    grid-template-columns: 1fr;
    gap: 18px;
  }

  .wf-right-col {
    align-items: flex-start;
    text-align: left;
    padding-left: 0;
  }

  .wf-attention-top {
    align-items: flex-start;
  }
}
</style>
