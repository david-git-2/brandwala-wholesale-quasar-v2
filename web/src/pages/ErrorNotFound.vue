<template>
  <main class="tf-not-found flex flex-center q-pa-md">
    <section class="tf-not-found__card text-center">
      <div class="tf-not-found__badge">
        <i class="ph ph-warning-circle" aria-hidden="true" />
        <span>404 · Route not found</span>
      </div>

      <div class="tf-not-found__illustration q-my-md" aria-hidden="true">
        <svg
          viewBox="0 0 320 180"
          fill="none"
          xmlns="http://www.w3.org/2000/svg"
          class="tf-not-found__svg"
        >
          <!-- Subtle grid / manifest backdrop -->
          <rect
            x="24"
            y="18"
            width="272"
            height="144"
            rx="16"
            class="svg-backdrop"
          />
          <line x1="24" y1="54" x2="296" y2="54" class="svg-grid-line" />
          <line x1="24" y1="126" x2="296" y2="126" class="svg-grid-line" />

          <!-- Dashed trade / shipment route with a dead-end break -->
          <path
            d="M46 132 C74 132, 76 74, 108 74"
            class="svg-route-line"
            stroke-dasharray="5 5"
          />
          <circle cx="46" cy="132" r="5" class="svg-node-muted" />

          <path
            d="M212 74 C244 74, 246 112, 274 112"
            class="svg-route-line"
            stroke-dasharray="5 5"
          />
          <circle cx="274" cy="112" r="5" class="svg-node-accent" />

          <!-- Central unrouted cargo crate -->
          <g transform="translate(116, 40)">
            <rect
              x="0"
              y="18"
              width="88"
              height="68"
              rx="10"
              class="svg-crate-body"
            />
            <!-- Crate lid / top seam -->
            <path d="M0 36 H88" class="svg-crate-stroke" />
            <!-- Shipping label -->
            <rect
              x="14"
              y="48"
              width="34"
              height="20"
              rx="4"
              class="svg-label-tag"
            />
            <line x1="20" y1="55" x2="42" y2="55" class="svg-label-line" />
            <line x1="20" y1="61" x2="35" y2="61" class="svg-label-line" />

            <!-- Compass / unknown destination badge -->
            <circle cx="72" cy="18" r="18" class="svg-badge-bg" />
            <path
              d="M67.5 13.5 C67.5 10.8 69.8 9 72.2 9 C74.8 9 76.8 10.7 76.8 13 C76.8 15 75.5 16 73.7 17 C72.6 17.6 72 18.3 72 19.8"
              class="svg-badge-glyph"
            />
            <circle cx="72" cy="24" r="1.4" class="svg-badge-dot" />
          </g>

          <!-- Floating 4 0 4 markers -->
          <text x="58" y="42" class="svg-code-mark">404</text>
          <text x="236" y="148" class="svg-code-mark">NO ROUTE</text>
        </svg>
      </div>

      <h1 class="tf-not-found__title">Page not found</h1>
      <p class="tf-not-found__subtitle">
        This destination isn’t on the manifest. The page may have moved or the link may be out of date.
      </p>

      <div v-if="missingPath" class="tf-not-found__path q-mb-md">
        <code>{{ missingPath }}</code>
      </div>

      <div class="tf-not-found__actions row items-center justify-center q-gutter-sm">
        <TfBtn
          variant="secondary"
          icon="ph ph-arrow-left"
          label="Go Back"
          @click="handleBack"
        />
        <TfBtn
          variant="primary"
          :icon="homeTarget.icon"
          :label="homeTarget.label"
          :to="homeTarget.to"
        />
      </div>
    </section>
  </main>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import TfBtn from 'src/components/ui/TfBtn.vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';

const route = useRoute();
const router = useRouter();
const authStore = useAuthStore();

const missingPath = computed(() => {
  const path = route.fullPath || route.path;
  return path && path !== '/' ? path : '';
});

const homeTarget = computed(() => {
  const paramSlug = typeof route.params?.tenantSlug === 'string' ? route.params.tenantSlug : '';
  const pathMatch = route.path.match(/^\/([^/]+)\/app(?:\/|$)/);
  const slug = paramSlug || pathMatch?.[1] || authStore.selectedTenant?.slug || '';

  if (slug) {
    return {
      label: 'Go to Dashboard',
      icon: 'ph ph-squares-four',
      to: `/${slug}/app/dashboard`,
    };
  }

  return {
    label: 'Go Home',
    icon: 'ph ph-house',
    to: '/',
  };
});

function handleBack() {
  if (window.history.length > 1) {
    router.back();
    return;
  }
  void router.push(homeTarget.value.to);
}
</script>

<style scoped lang="scss">
.tf-not-found {
  min-height: 100vh;
  background: var(--tf-neutral-canvas);
  color: var(--tf-neutral-ink);
  font-family: var(--tf-font-ui);
}

.tf-not-found__card {
  width: 100%;
  max-width: 480px;
  padding: 28px 24px;
  background: var(--tf-neutral-surface);
  border: 1px solid var(--tf-neutral-border);
  border-radius: var(--tf-radius-md, 12px);
}

.tf-not-found__badge {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  padding: 4px 10px;
  border-radius: var(--tf-radius-sm, 8px);
  background: var(--tf-theme-primary-soft);
  color: var(--tf-theme-primary);
  font-family: var(--tf-font-mono);
  font-size: 12px;
  font-weight: 600;
  letter-spacing: 0.02em;
}

.tf-not-found__illustration {
  display: flex;
  justify-content: center;
}

.tf-not-found__svg {
  width: 100%;
  max-width: 300px;
  height: auto;
}

.svg-backdrop {
  fill: var(--tf-neutral-canvas);
  stroke: var(--tf-neutral-border);
  stroke-width: 1.25;
}

.svg-grid-line {
  stroke: var(--tf-neutral-border);
  stroke-width: 1;
  stroke-dasharray: 3 4;
}

.svg-route-line {
  stroke: var(--tf-neutral-border-strong);
  stroke-width: 2;
  stroke-linecap: round;
}

.svg-node-muted {
  fill: var(--tf-neutral-surface);
  stroke: var(--tf-neutral-chrome);
  stroke-width: 2;
}

.svg-node-accent {
  fill: var(--tf-theme-primary-soft);
  stroke: var(--tf-theme-primary);
  stroke-width: 2;
}

.svg-crate-body {
  fill: var(--tf-neutral-surface);
  stroke: var(--tf-neutral-border-strong);
  stroke-width: 2;
}

.svg-crate-stroke {
  stroke: var(--tf-neutral-border-strong);
  stroke-width: 1.75;
}

.svg-label-tag {
  fill: var(--tf-theme-primary-soft);
  stroke: var(--tf-theme-primary);
  stroke-width: 1.25;
}

.svg-label-line {
  stroke: var(--tf-theme-primary);
  stroke-width: 1.5;
  stroke-linecap: round;
}

.svg-badge-bg {
  fill: var(--tf-theme-primary);
}

.svg-badge-glyph {
  stroke: var(--tf-theme-on-primary);
  stroke-width: 2.2;
  stroke-linecap: round;
  fill: none;
}

.svg-badge-dot {
  fill: var(--tf-theme-on-primary);
}

.svg-code-mark {
  fill: var(--tf-neutral-chrome);
  font-family: var(--tf-font-mono);
  font-size: 10px;
  font-weight: 600;
  letter-spacing: 0.08em;
}

.tf-not-found__title {
  margin: 0 0 8px;
  font-size: 22px;
  font-weight: 700;
  line-height: 1.25;
  color: var(--tf-neutral-ink);
}

.tf-not-found__subtitle {
  margin: 0 auto 16px;
  max-width: 360px;
  font-size: 14px;
  line-height: 1.5;
  color: var(--tf-neutral-muted);
}

.tf-not-found__path {
  display: inline-block;
  max-width: 100%;
  padding: 4px 10px;
  border-radius: var(--tf-radius-sm, 8px);
  background: var(--tf-neutral-canvas);
  border: 1px solid var(--tf-neutral-border);
  color: var(--tf-neutral-muted);
  font-family: var(--tf-font-mono);
  font-size: 12px;
  word-break: break-all;
}
</style>
