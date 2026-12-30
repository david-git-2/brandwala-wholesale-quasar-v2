<template>
  <Teleport to="body" :disabled="containInParent">
    <Transition name="app-resizable-overlay-panel" appear>
      <div
        v-if="modelValue"
        class="app-resizable-overlay-panel"
        :class="`app-resizable-overlay-panel--${side}`"
        :style="rootStyle"
        role="presentation"
      >
        <div
          class="app-resizable-overlay-panel__backdrop"
          aria-hidden="true"
          @click="close"
        />
        <aside
          ref="panelRef"
          class="app-resizable-overlay-panel__panel bg-white"
          :style="panelStyle"
          role="dialog"
          aria-modal="true"
          :aria-label="ariaLabel"
          tabindex="-1"
          @keydown="onPanelKeydown"
        >
          <div
            v-if="resizable"
            class="app-resizable-overlay-panel__resize"
            role="separator"
            tabindex="0"
            aria-orientation="vertical"
            aria-label="Resize panel"
            :aria-valuemin="minWidth"
            :aria-valuemax="maxWidth"
            :aria-valuenow="panelWidth"
            @mousedown.prevent="onResizePointerDown"
            @keydown="onResizeKeydown"
          >
            <span class="app-resizable-overlay-panel__anchor" aria-hidden="true">
              <span class="app-resizable-overlay-panel__anchor-grip" />
            </span>
          </div>
          <div class="app-resizable-overlay-panel__body column full-height no-wrap overflow-hidden">
            <slot />
          </div>
        </aside>
      </div>
    </Transition>
  </Teleport>
</template>

<script setup lang="ts">
import { computed, onUnmounted, ref, watch } from 'vue';

const props = withDefaults(
  defineProps<{
    modelValue: boolean;
    side?: 'left' | 'right';
    minWidth?: number;
    maxWidth?: number;
    defaultWidth?: number;
    /** Persist width in localStorage when set */
    storageKey?: string;
    ariaLabel?: string;
    zIndex?: number;
    /** Keep overlay in parent DOM (e.g. inside q-dialog) instead of teleporting to body */
    containInParent?: boolean;
    /** Show drag handle to resize panel width */
    resizable?: boolean;
  }>(),
  {
    side: 'right',
    minWidth: 320,
    maxWidth: 1200,
    defaultWidth: 680,
    ariaLabel: 'Side panel',
    zIndex: 6000,
    containInParent: false,
    resizable: true,
  },
);

const emit = defineEmits<{
  'update:modelValue': [value: boolean];
}>();

const panelRef = ref<HTMLElement | null>(null);
const panelWidth = ref(loadInitialWidth());
let previouslyFocusedEl: HTMLElement | null = null;

const FOCUSABLE_SELECTOR = [
  'a[href]',
  'button:not([disabled])',
  'input:not([disabled]):not([type="hidden"])',
  'select:not([disabled])',
  'textarea:not([disabled])',
  '[tabindex]:not([tabindex="-1"])',
].join(', ');

function getFocusableElements(container: HTMLElement): HTMLElement[] {
  return Array.from(container.querySelectorAll<HTMLElement>(FOCUSABLE_SELECTOR)).filter(
    (el) =>
      !el.hasAttribute('disabled') &&
      el.getAttribute('aria-hidden') !== 'true' &&
      el.tabIndex >= 0 &&
      window.getComputedStyle(el).display !== 'none' &&
      window.getComputedStyle(el).visibility !== 'hidden',
  );
}

function persistWidth() {
  if (props.storageKey) {
    try {
      localStorage.setItem(props.storageKey, String(panelWidth.value));
    } catch {
      /* ignore */
    }
  }
}

function onPanelKeydown(ev: KeyboardEvent) {
  if (ev.key === 'Escape') {
    ev.stopPropagation();
    close();
    return;
  }
  if (ev.key !== 'Tab') return;
  const panel = panelRef.value;
  if (!panel) return;
  const focusables = getFocusableElements(panel);
  if (!focusables.length) {
    ev.preventDefault();
    panel.focus();
    return;
  }
  const first = focusables[0]!;
  const last = focusables[focusables.length - 1]!;
  const active = document.activeElement as HTMLElement | null;

  if (ev.shiftKey) {
    if (!active || active === first || active === panel || !panel.contains(active)) {
      ev.preventDefault();
      last.focus();
    }
  } else if (!active || active === last || !panel.contains(active)) {
    ev.preventDefault();
    first.focus();
  }
}

function onResizeKeydown(ev: KeyboardEvent) {
  const step = ev.shiftKey ? 48 : 24;
  if (ev.key === 'ArrowLeft') {
    ev.preventDefault();
    const delta = props.side === 'right' ? step : -step;
    panelWidth.value = clampWidth(panelWidth.value + delta);
    persistWidth();
  } else if (ev.key === 'ArrowRight') {
    ev.preventDefault();
    const delta = props.side === 'right' ? -step : step;
    panelWidth.value = clampWidth(panelWidth.value + delta);
    persistWidth();
  }
}

function loadInitialWidth(): number {
  if (props.storageKey) {
    try {
      const raw = localStorage.getItem(props.storageKey);
      const n = raw ? Number.parseInt(raw, 10) : NaN;
      if (Number.isFinite(n)) {
        return clampWidth(n);
      }
    } catch {
      /* ignore */
    }
  }
  return clampWidth(props.defaultWidth);
}

function clampWidth(w: number): number {
  const max = Math.min(props.maxWidth, Math.floor(window.innerWidth * 0.96));
  return Math.min(max, Math.max(props.minWidth, w));
}

const panelStyle = computed(() => ({
  width: `${panelWidth.value}px`,
}));

const rootStyle = computed(() => ({
  zIndex: props.zIndex,
}));

function close() {
  emit('update:modelValue', false);
}

let resizing = false;
let startX = 0;
let startWidth = 0;

function onResizePointerDown(ev: MouseEvent) {
  resizing = true;
  startX = ev.clientX;
  startWidth = panelWidth.value;
  document.body.style.cursor = 'col-resize';
  document.body.style.userSelect = 'none';
  document.addEventListener('mousemove', onResizeMove);
  document.addEventListener('mouseup', onResizeEnd);
}

function onResizeMove(ev: MouseEvent) {
  if (!resizing) return;
  const delta = props.side === 'right' ? startX - ev.clientX : ev.clientX - startX;
  panelWidth.value = clampWidth(startWidth + delta);
}

function onResizeEnd() {
  if (!resizing) return;
  resizing = false;
  document.body.style.cursor = '';
  document.body.style.userSelect = '';
  document.removeEventListener('mousemove', onResizeMove);
  document.removeEventListener('mouseup', onResizeEnd);
  persistWidth();
}

function restorePreviousFocus() {
  const target = previouslyFocusedEl;
  previouslyFocusedEl = null;
  if (target && target.isConnected && typeof target.focus === 'function') {
    target.focus();
  }
}

function focusPanelOnOpen() {
  requestAnimationFrame(() => {
    const panel = panelRef.value;
    if (!panel) return;

    const autofocusEl =
      panel.querySelector<HTMLElement>('[data-autofocus="true"]') ??
      panel.querySelector<HTMLElement>(
        'input.q-field__native:not([disabled]):not([readonly]), textarea.q-field__native:not([disabled]):not([readonly])',
      );

    if (autofocusEl) {
      autofocusEl.focus();
      return;
    }

    panel.focus();
  });
}

watch(
  () => props.modelValue,
  (open, prevOpen) => {
    if (open) {
      if (!prevOpen && document.activeElement instanceof HTMLElement) {
        previouslyFocusedEl = document.activeElement;
      }
      panelWidth.value = clampWidth(panelWidth.value);
      focusPanelOnOpen();
    } else if (prevOpen) {
      restorePreviousFocus();
    }
  },
);

onUnmounted(() => {
  onResizeEnd();
  if (props.modelValue) {
    restorePreviousFocus();
  }
});
</script>

<style scoped>
.app-resizable-overlay-panel {
  position: fixed;
  inset: 0;
  z-index: 6000;
  pointer-events: none;
}

.app-resizable-overlay-panel__backdrop {
  position: absolute;
  top: var(--workspace-header-offset, 44px);
  left: 0;
  right: 0;
  bottom: 0;
  background: rgba(15, 23, 42, 0.28);
  pointer-events: auto;
}

.app-resizable-overlay-panel__panel {
  position: absolute;
  top: var(--workspace-header-offset, 44px);
  bottom: 0;
  display: flex;
  flex-direction: row;
  max-width: 96vw;
  overflow: hidden;
  border: 1px solid var(--tf-theme-border, #e2e8f0);
  box-shadow: -8px 0 32px rgba(15, 23, 42, 0.12);
  pointer-events: auto;
  outline: none;
}

.app-resizable-overlay-panel--right .app-resizable-overlay-panel__panel {
  right: 0;
  border-right: none;
  border-radius: var(--tf-radius-md, 12px) 0 0 var(--tf-radius-md, 12px);
}

.app-resizable-overlay-panel--left .app-resizable-overlay-panel__panel {
  left: 0;
  border-left: none;
  border-radius: 0 var(--tf-radius-md, 12px) var(--tf-radius-md, 12px) 0;
  box-shadow: 8px 0 32px rgba(15, 23, 42, 0.12);
}

.app-resizable-overlay-panel__resize {
  flex: 0 0 12px;
  width: 12px;
  cursor: col-resize;
  touch-action: none;
  position: relative;
  z-index: 1;
  border-right: 1px solid var(--tf-neutral-border);
  background: color-mix(in srgb, var(--tf-neutral-muted) 5%, var(--tf-neutral-surface));
}

.app-resizable-overlay-panel__anchor {
  position: absolute;
  top: 50%;
  left: 50%;
  transform: translate(-50%, -50%);
  display: flex;
  align-items: center;
  justify-content: center;
  width: 14px;
  height: 40px;
  border-radius: var(--tf-radius-pill, 999px);
  border: 1px solid var(--tf-theme-border, #e2e8f0);
  background: var(--tf-theme-surface, #fff);
  box-shadow: 0 1px 4px rgba(15, 23, 42, 0.1);
  pointer-events: none;
  transition:
    border-color 0.15s ease,
    box-shadow 0.15s ease;
}

.app-resizable-overlay-panel__anchor-grip {
  width: 4px;
  height: 18px;
  border-radius: 2px;
  background: repeating-linear-gradient(
    to bottom,
    var(--tf-theme-muted, #94a3b8) 0,
    var(--tf-theme-muted, #94a3b8) 2px,
    transparent 2px,
    transparent 5px
  );
}

.app-resizable-overlay-panel__resize:hover,
.app-resizable-overlay-panel__resize:active,
.app-resizable-overlay-panel__resize:focus-visible {
  outline: none;
  border-right-color: color-mix(in srgb, var(--q-primary, #059669) 35%, var(--tf-neutral-border));
}

.app-resizable-overlay-panel__resize:focus-visible .app-resizable-overlay-panel__anchor {
  outline: 2px solid var(--tf-theme-primary, var(--q-primary));
  outline-offset: 2px;
}

.app-resizable-overlay-panel__resize:hover .app-resizable-overlay-panel__anchor,
.app-resizable-overlay-panel__resize:active .app-resizable-overlay-panel__anchor {
  border-color: color-mix(in srgb, var(--q-primary, #059669) 45%, var(--tf-theme-border, #e2e8f0));
  box-shadow: 0 2px 8px rgba(15, 23, 42, 0.14);
}

.app-resizable-overlay-panel__resize:hover .app-resizable-overlay-panel__anchor-grip,
.app-resizable-overlay-panel__resize:active .app-resizable-overlay-panel__anchor-grip {
  background: repeating-linear-gradient(
    to bottom,
    var(--q-primary, #059669) 0,
    var(--q-primary, #059669) 2px,
    transparent 2px,
    transparent 5px
  );
}

.app-resizable-overlay-panel--right .app-resizable-overlay-panel__resize {
  order: -1;
}

.app-resizable-overlay-panel__body {
  flex: 1 1 auto;
  min-width: 0;
  min-height: 0;
}

.app-resizable-overlay-panel-enter-active,
.app-resizable-overlay-panel-leave-active {
  transition: opacity 0.2s ease;
}

.app-resizable-overlay-panel-enter-active .app-resizable-overlay-panel__panel,
.app-resizable-overlay-panel-leave-active .app-resizable-overlay-panel__panel {
  transition: transform 0.22s ease;
}

.app-resizable-overlay-panel-enter-from,
.app-resizable-overlay-panel-leave-to {
  opacity: 0;
}

.app-resizable-overlay-panel--right.app-resizable-overlay-panel-enter-from .app-resizable-overlay-panel__panel,
.app-resizable-overlay-panel--right.app-resizable-overlay-panel-leave-to .app-resizable-overlay-panel__panel {
  transform: translateX(100%);
}

.app-resizable-overlay-panel--left.app-resizable-overlay-panel-enter-from .app-resizable-overlay-panel__panel,
.app-resizable-overlay-panel--left.app-resizable-overlay-panel-leave-to .app-resizable-overlay-panel__panel {
  transform: translateX(-100%);
}
</style>
