<template>
  <div class="tf-craft-tabs__scroll" :class="scrollClass">
    <div
      ref="trackRef"
      class="tf-craft-tabs__track"
      role="tablist"
      :aria-label="ariaLabel"
      @keydown="onTabListKeydown"
    >
      <div
        v-if="indicator.visible"
        class="tf-craft-tabs__indicator"
        :style="{
          width: `${indicator.width}px`,
          transform: `translateX(${indicator.left}px)`,
          '--tab-accent': activeAccent,
        }"
        aria-hidden="true"
      />
      <button
        v-for="(tab, idx) in tabs"
        :key="String(tab.name)"
        :ref="(el) => setBtnRef(idx, el)"
        type="button"
        role="tab"
        class="tf-craft-tabs__item"
        :class="{ 'tf-craft-tabs__item--active': model === tab.name }"
        :style="{ '--tab-accent': resolveAccent(tab.color ?? color) }"
        :aria-selected="model === tab.name"
        :tabindex="model === tab.name ? 0 : -1"
        @click="model = tab.name"
      >
        <q-icon
          v-if="tab.icon"
          :name="tab.icon"
          size="15px"
          class="tf-craft-tabs__icon"
        />
        <span>{{ tab.label }}</span>
        <span
          v-if="showCount(tab)"
          class="tf-craft-tabs__count"
          :class="{ 'tf-craft-tabs__count--active': model === tab.name }"
        >
          {{ tab.count }}
        </span>
      </button>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, onMounted, ref, watch, type ComponentPublicInstance } from 'vue';

export type TfCraftTabColor = 'primary' | 'warning' | 'positive' | 'negative' | 'info';

export interface TfCraftTab {
  name: string | number;
  label: string;
  icon?: string;
  count?: number;
  color?: TfCraftTabColor | string;
}

const COLOR_MAP: Record<TfCraftTabColor, string> = {
  primary: 'var(--q-primary)',
  warning: 'var(--tf-warning)',
  positive: 'var(--tf-success)',
  negative: 'var(--tf-error)',
  info: 'var(--tf-info)',
};

const props = withDefaults(
  defineProps<{
    tabs: readonly TfCraftTab[];
    color?: TfCraftTabColor | string;
    ariaLabel?: string;
    countVisibility?: 'always' | 'positive';
    scrollClass?: string;
  }>(),
  {
    color: 'primary',
    ariaLabel: 'Section tabs',
    countVisibility: 'always',
    scrollClass: '',
  },
);

const model = defineModel<string | number>({ required: true });

const trackRef = ref<HTMLElement | null>(null);
const btnRefs = ref<(HTMLButtonElement | null)[]>([]);
const indicator = ref({ left: 0, width: 0, visible: false });

function setBtnRef(idx: number, el: Element | ComponentPublicInstance | null) {
  btnRefs.value[idx] = el instanceof HTMLButtonElement ? el : null;
}

function selectAndFocusIndex(idx: number) {
  const target = props.tabs[idx];
  if (!target) return;
  model.value = target.name;
  btnRefs.value[idx]?.focus();
}

function onTabListKeydown(e: KeyboardEvent) {
  const len = props.tabs.length;
  if (!len) return;
  const currentIdx = Math.max(0, props.tabs.findIndex((t) => t.name === model.value));
  if (e.key === 'ArrowRight') {
    e.preventDefault();
    selectAndFocusIndex((currentIdx + 1) % len);
  } else if (e.key === 'ArrowLeft') {
    e.preventDefault();
    selectAndFocusIndex((currentIdx - 1 + len) % len);
  } else if (e.key === 'Home') {
    e.preventDefault();
    selectAndFocusIndex(0);
  } else if (e.key === 'End') {
    e.preventDefault();
    selectAndFocusIndex(len - 1);
  }
}

function resolveAccent(c?: string): string {
  if (!c) return COLOR_MAP.primary;
  return COLOR_MAP[c as TfCraftTabColor] ?? c;
}

const activeAccent = computed(() => {
  const active = props.tabs.find((t) => t.name === model.value);
  return resolveAccent(active?.color ?? props.color);
});

function showCount(tab: TfCraftTab): boolean {
  if (tab.count === undefined) return false;
  if (props.countVisibility === 'positive') return tab.count > 0;
  return true;
}

function syncIndicator() {
  const idx = props.tabs.findIndex((t) => t.name === model.value);
  const btn = idx >= 0 ? btnRefs.value[idx] : null;
  if (!btn) {
    indicator.value = { left: 0, width: 0, visible: false };
    return;
  }
  indicator.value = {
    left: btn.offsetLeft - 4,
    width: btn.offsetWidth,
    visible: true,
  };
}

let ro: ResizeObserver | null = null;

onMounted(() => {
  void nextTick(syncIndicator);
  if (typeof ResizeObserver !== 'undefined' && trackRef.value) {
    ro = new ResizeObserver(() => syncIndicator());
    ro.observe(trackRef.value);
  }
});

onBeforeUnmount(() => {
  ro?.disconnect();
  ro = null;
});

watch(
  [model, () => props.tabs],
  () => {
    void nextTick(syncIndicator);
  },
  { deep: true },
);
</script>

<style scoped>
.tf-craft-tabs__scroll {
  overflow-x: auto;
  -webkit-overflow-scrolling: touch;
  scrollbar-width: none;
}

.tf-craft-tabs__scroll::-webkit-scrollbar {
  display: none;
}

.tf-craft-tabs__track {
  position: relative;
  display: inline-flex;
  gap: 4px;
  padding: 4px;
  border-radius: 10px;
  background: var(--tf-disabled-bg);
  min-width: min-content;
}

.tf-craft-tabs__indicator {
  position: absolute;
  top: 4px;
  bottom: 4px;
  left: 4px;
  border-radius: 8px;
  background: var(--tab-accent);
  pointer-events: none;
  transition:
    transform 220ms cubic-bezier(0.22, 1, 0.36, 1),
    width 220ms cubic-bezier(0.22, 1, 0.36, 1),
    background-color 180ms ease;
}

.tf-craft-tabs__item {
  position: relative;
  z-index: 1;
  flex: 0 0 auto;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  gap: 6px;
  min-height: 34px;
  border: none;
  background: transparent;
  color: var(--tf-neutral-muted);
  font-size: 12px;
  font-weight: 600;
  line-height: 1.2;
  padding: 6px 12px;
  border-radius: 8px;
  cursor: pointer;
  white-space: nowrap;
  transition: color 180ms ease, transform 120ms ease;
}

.tf-craft-tabs__item:active {
  transform: scale(0.98);
}

.tf-craft-tabs__item:focus-visible {
  outline: 2px solid var(--tf-theme-primary, var(--q-primary));
  outline-offset: 2px;
  box-shadow: var(--tf-focus-ring);
}

.tf-craft-tabs__item--active {
  color: #ffffff;
}

.tf-craft-tabs__item--active .tf-craft-tabs__icon {
  color: #ffffff;
}

.tf-craft-tabs__count {
  font-size: 10px;
  font-weight: 700;
  line-height: 1;
  padding: 2px 5px;
  border-radius: 999px;
  background: var(--tf-neutral-border);
  color: var(--tf-neutral-muted);
  transition: background-color 180ms ease, color 180ms ease;
}

.tf-craft-tabs__count--active {
  background: rgba(255, 255, 255, 0.22);
  color: #ffffff;
}
</style>
