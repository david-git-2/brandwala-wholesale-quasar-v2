<template>
  <nav
    class="tf-action-rail column items-center no-wrap"
    :class="[`tf-action-rail--${side}`]"
    :aria-label="ariaLabel"
  >
    <template v-for="item in orderedItems" :key="item.id">
      <div v-if="item.id === firstBottomId" class="tf-action-rail__spacer" />
      <div v-if="item.separatorBefore" class="tf-action-rail__divider" role="separator" />

      <q-btn
        flat
        dense
        :ripple="false"
        :to="item.to"
        :href="item.href"
        :target="item.target"
        :loading="item.loading"
        :disable="item.disable"
        :aria-label="item.ariaLabel ?? item.label"
        :aria-pressed="item.active ? 'true' : undefined"
        class="tf-action-rail__btn"
        :class="{ 'tf-action-rail__btn--active': item.active }"
        :style="itemButtonStyle(item)"
        @click="onItemClick(item)"
      >
        <slot :name="`icon-${item.id}`" :item="item">
          <span
            v-if="item.svg"
            class="tf-action-rail__svg"
            aria-hidden="true"
            v-html="item.svg"
          />
          <q-icon v-else-if="item.icon" :name="item.icon" size="20px" />
        </slot>

        <q-badge
          v-if="item.badge !== undefined && item.badge !== null && item.badge !== ''"
          floating
          rounded
          :color="item.badgeColor ?? 'primary'"
          :label="String(item.badge)"
        />

        <q-tooltip
          :anchor="side === 'right' ? 'center left' : 'center right'"
          :self="side === 'right' ? 'center right' : 'center left'"
          :offset="[8, 0]"
        >
          {{ item.label }}
        </q-tooltip>
      </q-btn>
    </template>
  </nav>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import type { RouteLocationRaw } from 'vue-router';

export interface TfActionRailItem {
  id: string;
  label: string;
  ariaLabel?: string;
  /** Phosphor or Quasar icon name (e.g. `ph ph-package`). */
  icon?: string;
  /** Optional inline SVG markup rendered with `currentColor`. */
  svg?: string;
  /** Quasar palette token (`primary`, `positive`, `warning`, `negative`, `info`, `secondary`, `accent`) or CSS color. */
  color?: string;
  to?: RouteLocationRaw;
  href?: string;
  target?: string;
  badge?: string | number;
  badgeColor?: string;
  active?: boolean;
  loading?: boolean;
  disable?: boolean;
  separatorBefore?: boolean;
  position?: 'top' | 'bottom';
  onClick?: () => void;
}

const QUASAR_COLORS = new Set([
  'primary',
  'secondary',
  'accent',
  'positive',
  'negative',
  'info',
  'warning',
  'neutral',
]);

function resolveColor(color?: string): string {
  if (!color) return 'var(--tf-neutral-ink)';
  const trimmed = color.trim();
  return QUASAR_COLORS.has(trimmed) ? `var(--q-${trimmed})` : trimmed;
}

const props = withDefaults(
  defineProps<{
    items: readonly TfActionRailItem[];
    ariaLabel?: string;
    side?: 'right' | 'left';
  }>(),
  {
    ariaLabel: 'Quick actions',
    side: 'right',
  },
);

const orderedItems = computed(() => [
  ...props.items.filter((item) => item.position !== 'bottom'),
  ...props.items.filter((item) => item.position === 'bottom'),
]);
const firstBottomId = computed(() => props.items.find((item) => item.position === 'bottom')?.id);

const emit = defineEmits<{
  (e: 'action', item: TfActionRailItem): void;
}>();

function itemButtonStyle(item: TfActionRailItem): Record<string, string> {
  const resolved = resolveColor(item.color);
  return {
    '--tf-rail-accent': resolved,
    color: resolved,
  };
}

function onItemClick(item: TfActionRailItem) {
  if (item.disable) return;
  item.onClick?.();
  emit('action', item);
}
</script>

<style scoped>
.tf-action-rail {
  width: 48px;
  flex-shrink: 0;
  gap: 6px;
  padding: 6px 4px;
  background-color: var(--tf-neutral-surface);
  overflow-y: auto;
  overflow-x: hidden;
}

.tf-action-rail--right {
  border-left: 1px solid var(--tf-neutral-border);
  margin-left: 6px;
}

.tf-action-rail--left {
  border-right: 1px solid var(--tf-neutral-border);
  margin-right: 6px;
}

.tf-action-rail__divider {
  width: 24px;
  height: 1px;
  background-color: var(--tf-neutral-border);
  margin: 2px 0;
  flex-shrink: 0;
}

.tf-action-rail__spacer {
  flex: 1 1 0;
  min-height: 8px;
}

.tf-action-rail__btn {
  width: 36px;
  height: 36px;
  min-width: 36px;
  min-height: 36px;
  border-radius: var(--tf-radius-sm);
  background-color: color-mix(in srgb, var(--tf-rail-accent, var(--tf-neutral-ink)) 8%, transparent);
  transition:
    background-color var(--tf-dur-fast) var(--tf-ease),
    border-color var(--tf-dur-fast) var(--tf-ease),
    transform var(--tf-dur-fast) var(--tf-ease);
}

.tf-action-rail__btn:hover:not(:disabled) {
  background-color: color-mix(in srgb, var(--tf-rail-accent, var(--tf-neutral-ink)) 16%, transparent);
}

.tf-action-rail__btn--active {
  background-color: color-mix(in srgb, var(--tf-rail-accent, var(--tf-neutral-ink)) 18%, transparent);
  box-shadow: inset 0 0 0 1px color-mix(in srgb, var(--tf-rail-accent, var(--tf-neutral-ink)) 40%, transparent);
}

.tf-action-rail__svg {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  width: 20px;
  height: 20px;
  line-height: 1;
}

.tf-action-rail__svg :deep(svg) {
  width: 20px;
  height: 20px;
  display: block;
}

@media (max-width: 599px) {
  .tf-action-rail {
    width: 42px;
    padding: 4px 2px;
  }

  .tf-action-rail__btn {
    width: 34px;
    height: 34px;
    min-width: 34px;
    min-height: 34px;
  }
}
</style>
