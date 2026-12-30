<template>
  <div class="tf-drawer-section-tabs__scroll" :class="scrollClass">
    <div
      ref="trackRef"
      class="tf-drawer-section-tabs__track"
      role="tablist"
      :aria-label="ariaLabel"
      @keydown="onTabListKeydown"
    >
      <span
        v-if="indicatorReady"
        class="tf-drawer-section-tabs__indicator"
        :class="{ 'tf-drawer-section-tabs__indicator--animate': indicatorAnimate }"
        :style="indicatorStyle"
        aria-hidden="true"
      />
      <button
        v-for="tab in tabs"
        :key="String(tab.name)"
        :ref="(el) => setTabRef(tab.name, el)"
        type="button"
        role="tab"
        class="tf-drawer-section-tabs__item"
        :class="{
          'tf-drawer-section-tabs__item--active': model === tab.name,
          'tf-drawer-section-tabs__item--solid': model === tab.name && Boolean(tab.activeColor),
          'tf-drawer-section-tabs__item--fallback': !indicatorReady && model === tab.name,
        }"
        :style="activeTabTextStyle(tab)"
        :disabled="tab.disable"
        :aria-selected="model === tab.name"
        :tabindex="model === tab.name ? 0 : -1"
        @click="model = tab.name"
      >
        <q-icon v-if="tab.icon" :name="tab.icon" size="15px" class="tf-drawer-section-tabs__icon" />
        <span>{{ tab.label }}</span>
        <span
          v-if="showCount(tab)"
          class="tf-drawer-section-tabs__count"
          :class="{
            'tf-drawer-section-tabs__count--active': model === tab.name,
            'tf-drawer-section-tabs__count--solid': model === tab.name && Boolean(tab.activeColor),
          }"
        >
          {{ tab.count }}
        </span>
      </button>
    </div>
  </div>
</template>

<script setup lang="ts">
import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  ref,
  watch,
  type ComponentPublicInstance,
} from 'vue';

export interface TfDrawerSectionTab {
  name: string | number;
  label: string;
  icon?: string;
  count?: number;
  disable?: boolean;
  /** Optional active accent color (Quasar color name like 'positive'/'warning' or CSS color). */
  activeColor?: string;
}

const QUASAR_COLORS = new Set(['primary', 'secondary', 'accent', 'positive', 'negative', 'info', 'warning']);

function resolveColor(color: string): string {
  const trimmed = color.trim();
  return QUASAR_COLORS.has(trimmed) ? `var(--q-${trimmed})` : trimmed;
}

const props = withDefaults(
  defineProps<{
    tabs: readonly TfDrawerSectionTab[];
    ariaLabel?: string;
    /** When `positive`, count badge shows only if count &gt; 0. */
    countVisibility?: 'always' | 'positive';
    scrollClass?: string;
  }>(),
  {
    ariaLabel: 'Section tabs',
    countVisibility: 'always',
    scrollClass: '',
  },
);

const model = defineModel<string | number>({ required: true });

const trackRef = ref<HTMLElement | null>(null);
const tabRefs = new Map<string, HTMLElement>();
const indicatorLeft = ref(0);
const indicatorWidth = ref(0);
const indicatorReady = ref(false);
const indicatorAnimate = ref(false);

function setTabRef(name: string | number, el: Element | ComponentPublicInstance | null) {
  const key = String(name);
  if (el instanceof HTMLElement) {
    tabRefs.set(key, el);
  } else {
    tabRefs.delete(key);
  }
}

function onTabListKeydown(e: KeyboardEvent) {
  const enabled = props.tabs.filter((t) => !t.disable);
  if (!enabled.length) return;
  const currentIdx = Math.max(0, enabled.findIndex((t) => t.name === model.value));
  let nextTab: TfDrawerSectionTab | undefined;
  if (e.key === 'ArrowRight') {
    e.preventDefault();
    nextTab = enabled[(currentIdx + 1) % enabled.length];
  } else if (e.key === 'ArrowLeft') {
    e.preventDefault();
    nextTab = enabled[(currentIdx - 1 + enabled.length) % enabled.length];
  } else if (e.key === 'Home') {
    e.preventDefault();
    nextTab = enabled[0];
  } else if (e.key === 'End') {
    e.preventDefault();
    nextTab = enabled[enabled.length - 1];
  }
  if (nextTab) {
    model.value = nextTab.name;
    tabRefs.get(String(nextTab.name))?.focus();
  }
}

function activeTabTextStyle(tab: TfDrawerSectionTab): Record<string, string> | undefined {
  if (model.value !== tab.name || !tab.activeColor) return undefined;
  return { color: '#ffffff' };
}

const activeTab = computed(() => props.tabs.find((t) => t.name === model.value) ?? null);

const indicatorStyle = computed((): Record<string, string> => {
  const color = activeTab.value?.activeColor ? resolveColor(activeTab.value.activeColor) : null;
  return {
    width: `${indicatorWidth.value}px`,
    transform: `translate3d(${indicatorLeft.value}px, 0, 0)`,
    backgroundColor: color ?? 'var(--tf-neutral-surface)',
    borderColor: color ?? 'var(--tf-neutral-border)',
  };
});

function measureIndicator(animate: boolean) {
  const el = tabRefs.get(String(model.value));
  if (!el) {
    indicatorReady.value = false;
    return;
  }
  indicatorLeft.value = el.offsetLeft;
  indicatorWidth.value = el.offsetWidth;
  if (!indicatorReady.value) {
    indicatorAnimate.value = false;
    indicatorReady.value = true;
    requestAnimationFrame(() => {
      indicatorAnimate.value = true;
    });
  } else {
    indicatorAnimate.value = animate;
  }
}

let resizeObserver: ResizeObserver | null = null;

onMounted(() => {
  void nextTick(() => measureIndicator(false));
  if (typeof ResizeObserver !== 'undefined' && trackRef.value) {
    resizeObserver = new ResizeObserver(() => measureIndicator(false));
    resizeObserver.observe(trackRef.value);
  }
});

onBeforeUnmount(() => {
  resizeObserver?.disconnect();
  resizeObserver = null;
});

watch(
  [model, () => props.tabs],
  () => {
    void nextTick(() => measureIndicator(true));
  },
  { deep: true },
);

function showCount(tab: TfDrawerSectionTab): boolean {
  if (tab.count === undefined) return false;
  if (props.countVisibility === 'positive') return tab.count > 0;
  return true;
}
</script>

<style scoped>
.tf-drawer-section-tabs__scroll {
  overflow-x: auto;
  -webkit-overflow-scrolling: touch;
  scrollbar-width: none;
}

.tf-drawer-section-tabs__scroll::-webkit-scrollbar {
  display: none;
}

.tf-drawer-section-tabs__track {
  position: relative;
  display: inline-flex;
  gap: 4px;
  padding: 4px;
  border-radius: 10px;
  background: var(--tf-disabled-bg);
  min-width: min-content;
}

.tf-drawer-section-tabs__indicator {
  position: absolute;
  top: 4px;
  left: 0;
  height: calc(100% - 8px);
  border-radius: 8px;
  border: 1px solid var(--tf-neutral-border);
  box-shadow: 0 1px 3px rgba(15, 23, 42, 0.08);
  pointer-events: none;
  z-index: 0;
  will-change: transform, width;
}

.tf-drawer-section-tabs__indicator--animate {
  transition:
    transform 220ms cubic-bezier(0.22, 1, 0.36, 1),
    width 220ms cubic-bezier(0.22, 1, 0.36, 1),
    background-color 180ms ease,
    border-color 180ms ease;
}

.tf-drawer-section-tabs__item {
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
  transition:
    color 160ms ease,
    transform 120ms ease;
}

.tf-drawer-section-tabs__item:active:not(:disabled) {
  transform: scale(0.98);
}

.tf-drawer-section-tabs__item:focus-visible {
  outline: 2px solid var(--tf-theme-primary, var(--q-primary));
  outline-offset: 2px;
  box-shadow: var(--tf-focus-ring);
}

.tf-drawer-section-tabs__item:hover {
  color: var(--tf-neutral-ink);
}

.tf-drawer-section-tabs__item:disabled {
  opacity: 0.55;
  cursor: not-allowed;
}

.tf-drawer-section-tabs__item--active {
  color: var(--q-primary);
}

.tf-drawer-section-tabs__item--solid,
.tf-drawer-section-tabs__item--solid:hover {
  color: #ffffff;
}

.tf-drawer-section-tabs__item--fallback {
  background: var(--tf-neutral-surface);
  outline: 1px solid var(--tf-neutral-border);
}

.tf-drawer-section-tabs__item--active .tf-drawer-section-tabs__icon {
  color: inherit;
}

.tf-drawer-section-tabs__count {
  font-size: 10px;
  font-weight: 700;
  line-height: 1;
  padding: 2px 5px;
  border-radius: 999px;
  background: var(--tf-neutral-border);
  color: var(--tf-neutral-muted);
  transition:
    background-color 160ms ease,
    color 160ms ease;
}

.tf-drawer-section-tabs__count--active {
  background: color-mix(in srgb, var(--q-primary) 12%, var(--tf-neutral-surface));
  color: var(--q-primary);
}

.tf-drawer-section-tabs__count--solid {
  background: rgba(255, 255, 255, 0.22);
  color: #ffffff;
}

@media (prefers-reduced-motion: reduce) {
  .tf-drawer-section-tabs__indicator--animate,
  .tf-drawer-section-tabs__item,
  .tf-drawer-section-tabs__count {
    transition: none;
  }
}
</style>
