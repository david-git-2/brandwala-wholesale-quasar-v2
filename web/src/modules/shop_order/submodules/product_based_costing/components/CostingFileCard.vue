<template>
  <div class="pbc-files-list-container">
    <div
      v-for="item in items"
      :key="item.id"
      class="order-list-row cursor-pointer"
      tabindex="0"
      role="button"
      @click="handleSelect(item)"
      @keydown.enter="handleSelect(item)"
      @keydown.space.prevent="handleSelect(item)"
    >
      <div class="order-list-row__col order-list-row__col--identity min-width-0">
        <div class="order-card__title ellipsis">
          <span class="order-card__order-no font-mono">#{{ item.id }}</span>
          {{ ' ' }}
          {{ item.name || $t('product_based_costing.untitled') }}
        </div>
        <div class="order-card__reference order-card__ops-line ellipsis">
          {{
            $t('product_based_costing.created_for', {
              name:
                item.customer_group_name ||
                $t('product_based_costing.customer_none'),
            })
          }}
        </div>
      </div>

      <div class="order-list-row__col order-list-row__col--status">
        <div class="row items-center no-wrap q-gutter-x-xs justify-end">
          <TfStatusBadge
            unique="pbc"
            :status="normalizeStatus(item.status)"
            :label="statusLabel(item.status)"
          />
          <TfBtn variant="icon" icon="ph ph-dots-three-vertical" aria-label="File actions" @click.stop>
            <q-menu auto-close>
              <q-list dense style="min-width: 140px">
                <q-item clickable v-ripple @click="handleCopy(item)">
                  <q-item-section>{{ $t('product_based_costing.copy') }}</q-item-section>
                </q-item>
                <q-item clickable v-ripple @click="handleEdit(item)">
                  <q-item-section>{{ $t('product_based_costing.edit') }}</q-item-section>
                </q-item>
                <q-item clickable v-ripple @click="handleDelete(item)">
                  <q-item-section class="text-negative">
                    {{ $t('product_based_costing.delete') }}
                  </q-item-section>
                </q-item>
              </q-list>
            </q-menu>
          </TfBtn>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { useI18n } from 'vue-i18n';
import TfBtn from 'src/components/ui/TfBtn.vue';
import TfStatusBadge from 'src/components/ui/TfStatusBadge.vue';
import type { ProductBasedCostingFileListRow } from '../types';
import { normalizePbcFileStatus } from '../composables/useProductBasedCostingFileDetailsState';

defineProps<{
  items: ProductBasedCostingFileListRow[];
}>();

const emit = defineEmits<{
  (event: 'select', item: ProductBasedCostingFileListRow): void;
  (event: 'copy', item: ProductBasedCostingFileListRow): void;
  (event: 'edit', item: ProductBasedCostingFileListRow): void;
  (event: 'delete', item: ProductBasedCostingFileListRow): void;
}>();

const { t, te } = useI18n();

const statusLabel = (status: string | null | undefined) => {
  const value = normalizePbcFileStatus((status ?? 'pending').trim().toLowerCase() || 'pending');
  const key = `product_based_costing.status_${value}`;
  return te(key) ? t(key) : value.replaceAll('_', ' ');
};

const handleSelect = (item: ProductBasedCostingFileListRow) => {
  emit('select', item);
};

const handleEdit = (item: ProductBasedCostingFileListRow) => {
  emit('edit', item);
};

const handleCopy = (item: ProductBasedCostingFileListRow) => {
  emit('copy', item);
};

const handleDelete = (item: ProductBasedCostingFileListRow) => {
  emit('delete', item);
};

const normalizeStatus = (status: string | null | undefined) =>
  normalizePbcFileStatus((status ?? '').trim().toLowerCase() || 'pending');
</script>

<style scoped>
.pbc-files-list-container {
  display: flex;
  flex-direction: column;
}

.order-list-row {
  display: grid;
  grid-template-columns: minmax(0, 1fr) auto;
  column-gap: 20px;
  row-gap: 4px;
  align-items: center;
  padding: 14px 16px;
  border-bottom: 1px solid var(--tf-neutral-border);
  background: var(--tf-neutral-surface);
  transition:
    background-color var(--tf-dur-fast, 0.15s) ease,
    border-color var(--tf-dur-fast, 0.15s) ease;
}

.order-list-row:last-child {
  border-bottom: none;
}

.order-list-row:hover,
.order-list-row:focus-within {
  background: var(--tf-hover-bg);
}

.order-list-row:focus-visible {
  outline: 2px solid var(--tf-theme-primary, var(--q-primary));
  outline-offset: -2px;
}

.order-list-row__col--identity {
  display: flex;
  flex-direction: column;
  gap: 4px;
}

.order-list-row__col--status {
  display: flex;
  flex-direction: column;
  align-items: flex-end;
  gap: 6px;
  min-width: 108px;
}

.order-card__title {
  font-size: 15px;
  font-weight: 600;
  line-height: 1.25;
  color: var(--tf-neutral-ink, #0f172a);
}

.order-card__reference {
  gap: 4px;
  font-size: 13px;
  line-height: 1.25;
}

.order-card__order-no {
  font-size: 13px;
  letter-spacing: 0.02em;
  color: var(--tf-neutral-ink, #334155);
}

.order-card__ops-line {
  font-size: 13px;
  line-height: 1.35;
  color: var(--tf-neutral-muted, #64748b);
}

.font-mono {
  font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;
}

.min-width-0 {
  min-width: 0;
}

body.body--dark .order-list-row {
  border-color: var(--tf-neutral-border);
}
</style>