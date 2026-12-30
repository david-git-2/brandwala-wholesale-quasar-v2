<template>
  <div
    class="standard-emblem"
    :class="[
      `standard-emblem--${size}`,
      `standard-emblem--${tone}`,
    ]"
    aria-hidden="true"
  >
    <!-- OWASP ASVS Shield -->
    <svg v-if="svgKey === 'owasp'" viewBox="0 0 24 24" fill="none" class="standard-emblem__svg">
      <path
        d="M12 2.5L4.5 5.8v5.4c0 5.1 3.2 9.4 7.5 10.8 4.3-1.4 7.5-5.7 7.5-10.8V5.8L12 2.5z"
        fill="currentColor"
        fill-opacity="0.16"
        stroke="currentColor"
        stroke-width="1.7"
        stroke-linejoin="round"
      />
      <path
        d="M9 12.2l2.1 2.1 4-4.2"
        stroke="currentColor"
        stroke-width="1.9"
        stroke-linecap="round"
        stroke-linejoin="round"
      />
    </svg>

    <!-- IAS 21 FX Swap -->
    <svg v-else-if="svgKey === 'fx'" viewBox="0 0 24 24" fill="none" class="standard-emblem__svg">
      <circle cx="12" cy="12" r="9" fill="currentColor" fill-opacity="0.12" />
      <path
        d="M7.5 9.5h9l-2.3-2.3M16.5 14.5h-9l2.3 2.3"
        stroke="currentColor"
        stroke-width="1.75"
        stroke-linecap="round"
        stroke-linejoin="round"
      />
    </svg>

    <!-- ISO 4217 Currency -->
    <svg v-else-if="svgKey === 'currency'" viewBox="0 0 24 24" fill="none" class="standard-emblem__svg">
      <circle
        cx="12"
        cy="12"
        r="8.5"
        fill="currentColor"
        fill-opacity="0.14"
        stroke="currentColor"
        stroke-width="1.7"
      />
      <path
        d="M14.5 9.2a3 3 0 0 0-5 2.3v1a3 3 0 0 0 5 2.3M7.5 11h4.5M7.5 13h4.5"
        stroke="currentColor"
        stroke-width="1.7"
        stroke-linecap="round"
      />
    </svg>

    <!-- ISO 8601 Calendar -->
    <svg v-else-if="svgKey === 'calendar'" viewBox="0 0 24 24" fill="none" class="standard-emblem__svg">
      <rect
        x="3.5"
        y="5"
        width="17"
        height="15.5"
        rx="3"
        fill="currentColor"
        fill-opacity="0.12"
        stroke="currentColor"
        stroke-width="1.7"
      />
      <path
        d="M3.5 9.5h17M8 3.2v3M16 3.2v3M9.5 14.5l1.7 1.7 3.5-3.5"
        stroke="currentColor"
        stroke-width="1.7"
        stroke-linecap="round"
        stroke-linejoin="round"
      />
    </svg>

    <!-- ITU-T E.164 Phone -->
    <svg v-else-if="svgKey === 'phone'" viewBox="0 0 24 24" fill="none" class="standard-emblem__svg">
      <path
        d="M6.5 4.5h3l1.3 3.6-1.8 1.4a11 11 0 0 0 5.5 5.5l1.4-1.8 3.6 1.3v3a1.8 1.8 0 0 1-2 1.8A13.5 13.5 0 0 1 4.7 6.5a1.8 1.8 0 0 1 1.8-2z"
        fill="currentColor"
        fill-opacity="0.15"
        stroke="currentColor"
        stroke-width="1.7"
        stroke-linejoin="round"
      />
      <path
        d="M14.5 5.5a4 4 0 0 1 4 4M14.5 8.5a1.5 1.5 0 0 1 1.5 1.5"
        stroke="currentColor"
        stroke-width="1.6"
        stroke-linecap="round"
      />
    </svg>

    <!-- GS1 / Code 128 Barcode -->
    <svg v-else-if="svgKey === 'barcode'" viewBox="0 0 24 24" fill="none" class="standard-emblem__svg">
      <rect x="3" y="5" width="18" height="14" rx="2.5" fill="currentColor" fill-opacity="0.12" />
      <path
        d="M6 7.5v9M8.5 7.5v9M11.5 7.5v9M13.5 7.5v9M16 7.5v9M18 7.5v9"
        stroke="currentColor"
        stroke-width="1.6"
        stroke-linecap="round"
      />
      <path d="M4.5 12h15" stroke="currentColor" stroke-width="1.2" stroke-opacity="0.55" />
    </svg>

    <!-- WCAG Accessibility / Contrast -->
    <svg v-else-if="svgKey === 'wcag'" viewBox="0 0 24 24" fill="none" class="standard-emblem__svg">
      <circle
        cx="12"
        cy="12"
        r="8.5"
        fill="currentColor"
        fill-opacity="0.12"
        stroke="currentColor"
        stroke-width="1.7"
      />
      <path d="M12 3.5a8.5 8.5 0 0 1 0 17V3.5z" fill="currentColor" fill-opacity="0.35" />
    </svg>

    <!-- ISO 80000-1 Units -->
    <svg v-else-if="svgKey === 'units'" viewBox="0 0 24 24" fill="none" class="standard-emblem__svg">
      <rect
        x="4"
        y="7"
        width="16"
        height="10"
        rx="2"
        fill="currentColor"
        fill-opacity="0.14"
        stroke="currentColor"
        stroke-width="1.7"
      />
      <path
        d="M8 7v3.5M12 7v4.5M16 7v3.5"
        stroke="currentColor"
        stroke-width="1.7"
        stroke-linecap="round"
      />
    </svg>

    <!-- ISO 3166 Globe -->
    <svg v-else-if="svgKey === 'globe'" viewBox="0 0 24 24" fill="none" class="standard-emblem__svg">
      <circle
        cx="12"
        cy="12"
        r="8.5"
        fill="currentColor"
        fill-opacity="0.13"
        stroke="currentColor"
        stroke-width="1.7"
      />
      <ellipse cx="12" cy="12" rx="3.8" ry="8.5" stroke="currentColor" stroke-width="1.5" />
      <path d="M4 9.5h16M4 14.5h16" stroke="currentColor" stroke-width="1.5" />
    </svg>

    <!-- IAS 2 Warehouse -->
    <svg v-else-if="svgKey === 'warehouse'" viewBox="0 0 24 24" fill="none" class="standard-emblem__svg">
      <path
        d="M3.5 9.5L12 4l8.5 5.5V19a1.5 1.5 0 0 1-1.5 1.5H5A1.5 1.5 0 0 1 3.5 19V9.5z"
        fill="currentColor"
        fill-opacity="0.13"
        stroke="currentColor"
        stroke-width="1.7"
        stroke-linejoin="round"
      />
      <rect x="8" y="13" width="8" height="7.5" rx="1" stroke="currentColor" stroke-width="1.6" />
      <path d="M8 16.5h8" stroke="currentColor" stroke-width="1.5" />
    </svg>

    <!-- GDPR Privacy Lock -->
    <svg v-else-if="svgKey === 'privacy'" viewBox="0 0 24 24" fill="none" class="standard-emblem__svg">
      <rect
        x="5"
        y="10.5"
        width="14"
        height="9.5"
        rx="2.5"
        fill="currentColor"
        fill-opacity="0.16"
        stroke="currentColor"
        stroke-width="1.7"
      />
      <path
        d="M8.5 10.5V7.8a3.5 3.5 0 0 1 7 0v2.7"
        stroke="currentColor"
        stroke-width="1.7"
        stroke-linecap="round"
      />
      <circle cx="12" cy="15.2" r="1.2" fill="currentColor" />
    </svg>

    <!-- BCP 47 Locale -->
    <svg v-else-if="svgKey === 'locale'" viewBox="0 0 24 24" fill="none" class="standard-emblem__svg">
      <rect
        x="3.5"
        y="4.5"
        width="11"
        height="9"
        rx="2"
        fill="currentColor"
        fill-opacity="0.15"
        stroke="currentColor"
        stroke-width="1.65"
      />
      <rect
        x="9.5"
        y="10.5"
        width="11"
        height="9"
        rx="2"
        fill="currentColor"
        fill-opacity="0.1"
        stroke="currentColor"
        stroke-width="1.65"
      />
      <path
        d="M7 9h4M9 7v4"
        stroke="currentColor"
        stroke-width="1.5"
        stroke-linecap="round"
      />
    </svg>

    <!-- SemVer Release Tag -->
    <svg v-else viewBox="0 0 24 24" fill="none" class="standard-emblem__svg">
      <path
        d="M4.5 12.2V6a1.5 1.5 0 0 1 1.5-1.5h6.2l7.3 7.3a1.5 1.5 0 0 1 0 2.1l-5.6 5.6a1.5 1.5 0 0 1-2.1 0L4.5 12.2z"
        fill="currentColor"
        fill-opacity="0.15"
        stroke="currentColor"
        stroke-width="1.7"
        stroke-linejoin="round"
      />
      <circle cx="8.5" cy="8.5" r="1.2" fill="currentColor" />
    </svg>
  </div>
</template>

<script setup lang="ts">
import type { StandardSvgKey } from '../standardsCatalog';

withDefaults(
  defineProps<{
    svgKey: StandardSvgKey;
    size?: 'md' | 'lg';
    tone?: 'done' | 'progress';
  }>(),
  {
    size: 'md',
    tone: 'progress',
  },
);
</script>

<style scoped>
.standard-emblem {
  border-radius: 10px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
  border: 1px solid transparent;
}

.standard-emblem--done {
  color: var(--tf-status-done);
  background: var(--tf-status-done-soft);
  border-color: color-mix(in srgb, var(--tf-status-done) 22%, transparent);
}

.standard-emblem--progress {
  color: var(--tf-brand-accent);
  background: var(--tf-theme-primary-soft);
  border-color: color-mix(in srgb, var(--tf-brand-accent) 18%, transparent);
}

.standard-emblem--md {
  width: 40px;
  height: 40px;
}

.standard-emblem--lg {
  width: 44px;
  height: 44px;
}

.standard-emblem__svg {
  width: 22px;
  height: 22px;
}

.standard-emblem--lg .standard-emblem__svg {
  width: 24px;
  height: 24px;
}
</style>
