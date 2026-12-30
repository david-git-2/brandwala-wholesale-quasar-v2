<template>
  <div class="user-profile-menu row items-center no-wrap">
    <q-btn flat dense no-caps class="user-profile-btn" aria-label="User profile">
      <div class="row items-center no-wrap q-gutter-x-xs">
        <q-avatar size="28px" class="user-profile-btn__avatar">
          <img
            v-if="userAvatarUrl"
            :src="userAvatarUrl"
            referrerpolicy="no-referrer"
            alt="Profile avatar"
          />
          <span v-else class="user-profile-btn__initials">{{ userInitials }}</span>
        </q-avatar>
      </div>

      <!-- Profile Dropdown Menu -->
      <q-menu
        anchor="bottom end"
        self="top end"
        :offset="[0, 8]"
        @show="loadReleaseVersions"
      >
        <div class="user-profile-dropdown">
        <div class="user-profile-dropdown__header q-pa-md">
          <div class="row items-center no-wrap q-gutter-x-sm">
            <q-avatar size="34px" class="user-profile-btn__avatar">
              <img
                v-if="userAvatarUrl"
                :src="userAvatarUrl"
                referrerpolicy="no-referrer"
                alt="Profile avatar"
              />
              <span v-else class="user-profile-btn__initials">{{ userInitials }}</span>
            </q-avatar>

            <div class="col min-width-0">
              <div class="user-profile-dropdown__name ellipsis">{{ userName }}</div>
              <div class="user-profile-dropdown__email ellipsis">{{ userEmail }}</div>
            </div>
          </div>

          <div v-if="currentRoleLabel" class="q-mt-sm">
            <span class="user-profile-dropdown__badge">
              {{ currentRoleLabel }}
            </span>
          </div>
          <div v-if="releaseVersions" class="user-profile-dropdown__releases q-mt-sm">
            <div class="user-profile-dropdown__release-row">
              <span class="user-profile-dropdown__release-kind">API</span>
              <span class="user-profile-dropdown__release-meta">
                <span class="user-profile-dropdown__release-version">
                  {{ formatReleaseVersionLabel(releaseVersions.backend_version) }}
                </span>
                <span
                  v-if="formatReleaseDeployedDate(releaseVersions.backend_updated_at)"
                  class="user-profile-dropdown__release-date"
                >
                  {{ formatReleaseDeployedDate(releaseVersions.backend_updated_at) }}
                </span>
              </span>
            </div>
            <div class="user-profile-dropdown__release-row">
              <span class="user-profile-dropdown__release-kind">App</span>
              <span class="user-profile-dropdown__release-meta">
                <span class="user-profile-dropdown__release-version">
                  {{ formatReleaseVersionLabel(releaseVersions.frontend_version) }}
                </span>
                <span
                  v-if="formatReleaseDeployedDate(releaseVersions.frontend_updated_at)"
                  class="user-profile-dropdown__release-date"
                >
                  {{ formatReleaseDeployedDate(releaseVersions.frontend_updated_at) }}
                </span>
              </span>
            </div>
          </div>
        </div>

        <div class="user-profile-dropdown__body">
        <q-list dense class="q-py-xs user-profile-dropdown__list">
          <!-- Workspace Info -->
          <template v-if="contextValue">
            <q-item-label header class="dropdown-header">
              Workspace
            </q-item-label>
            <q-item class="dropdown-item">
              <q-item-section avatar class="q-pr-none" style="min-width: 28px">
                <q-icon name="ph ph-buildings" size="xs" class="dropdown-item__icon" />
              </q-item-section>
              <q-item-section>
                <q-item-label class="text-caption text-weight-medium">{{ contextValue }}</q-item-label>
              </q-item-section>
            </q-item>
            <q-item
              v-if="isShopScope && canSwitchCompany"
              clickable
              v-close-popup
              class="dropdown-item"
              data-test="shop-profile-switch-company"
              @click="goSwitchCompany"
            >
              <q-item-section avatar class="q-pr-none" style="min-width: 28px">
                <q-icon name="ph ph-arrows-left-right" size="xs" class="dropdown-item__icon" />
              </q-item-section>
              <q-item-section>{{ $t('shop.switch_company') }}</q-item-section>
            </q-item>
            <q-separator class="q-my-xs dropdown-sep" />
          </template>

          <!-- Appearance -->
          <q-item-label header class="dropdown-header">
            Appearance
          </q-item-label>

          <q-item clickable class="dropdown-item" @click="toggleDarkMode">
            <q-item-section avatar class="q-pr-none" style="min-width: 28px">
              <q-icon :name="darkMode ? 'ph ph-moon' : 'ph ph-sun'" size="xs" class="dropdown-item__icon" />
            </q-item-section>
            <q-item-section>Dark Mode</q-item-section>
            <q-item-section side>
              <q-toggle :model-value="darkMode" dense color="primary" @update:model-value="toggleDarkMode" />
            </q-item-section>
          </q-item>

          <q-item v-if="!isShopScope" clickable class="dropdown-item" @click="toggleDensity">
            <q-item-section avatar class="q-pr-none" style="min-width: 28px">
              <q-icon name="ph ph-rows" size="xs" class="dropdown-item__icon" />
            </q-item-section>
            <q-item-section>Compact Rows</q-item-section>
            <q-item-section side>
              <q-toggle :model-value="density === 'compact'" dense color="primary" @update:model-value="toggleDensity" />
            </q-item-section>
          </q-item>

          <!-- Language -->
          <q-separator class="q-my-xs dropdown-sep" />
          <q-item-label header class="dropdown-header">
            Language
          </q-item-label>

          <q-item
            clickable
            class="dropdown-item"
            :active="locale === 'en-US'"
            active-class="dropdown-item--active"
            @click="setLocale('en-US')"
          >
            <q-item-section avatar class="q-pr-none" style="min-width: 28px">
              <q-icon name="ph ph-translate" size="xs" :class="locale === 'en-US' ? 'text-primary' : 'dropdown-item__icon'" />
            </q-item-section>
            <q-item-section>English</q-item-section>
            <q-item-section side v-if="locale === 'en-US'">
              <q-icon name="ph ph-check" size="xs" color="primary" />
            </q-item-section>
          </q-item>

          <q-item
            clickable
            class="dropdown-item"
            :active="locale === 'bn'"
            active-class="dropdown-item--active"
            @click="setLocale('bn')"
          >
            <q-item-section avatar class="q-pr-none" style="min-width: 28px">
              <q-icon name="ph ph-translate" size="xs" :class="locale === 'bn' ? 'text-primary' : 'dropdown-item__icon'" />
            </q-item-section>
            <q-item-section class="locale-bn">বাংলা</q-item-section>
            <q-item-section side v-if="locale === 'bn'">
              <q-icon name="ph ph-check" size="xs" color="primary" />
            </q-item-section>
          </q-item>

          <!-- Notifications (app scope) -->
          <template v-if="notificationsEnabled && authStore.scope === 'app'">
            <q-separator class="q-my-xs dropdown-sep" />
            <q-item clickable v-close-popup class="dropdown-item" data-test="profile-notifications-settings" @click="goNotificationPreferences">
              <q-item-section avatar class="q-pr-none" style="min-width: 28px">
                <q-icon name="ph ph-bell" size="xs" class="dropdown-item__icon" />
              </q-item-section>
              <q-item-section>Browser alerts</q-item-section>
            </q-item>
          </template>

          <!-- About System & Standards -->
          <template v-if="!isShopScope">
            <q-separator class="q-my-xs dropdown-sep" />
            <q-item
              v-if="authStore.scope === 'app' || authStore.scope === 'platform'"
              clickable
              v-close-popup
              class="dropdown-item"
              data-test="profile-system-standards"
              @click="goSystemStandards"
            >
              <q-item-section avatar class="q-pr-none" style="min-width: 28px">
                <q-icon name="ph ph-shield-check" size="xs" color="primary" />
              </q-item-section>
              <q-item-section>System Standards</q-item-section>
            </q-item>
            <q-item clickable v-close-popup class="dropdown-item" @click="showAboutDialog = true">
              <q-item-section avatar class="q-pr-none" style="min-width: 28px">
                <q-icon name="ph ph-info" size="xs" color="primary" />
              </q-item-section>
              <q-item-section>About System</q-item-section>
            </q-item>
          </template>

          <!-- Sign Out -->
          <q-separator class="q-my-xs dropdown-sep" />
          <q-item clickable v-close-popup class="dropdown-item text-negative" @click="onSignOut">
            <q-item-section avatar class="q-pr-none" style="min-width: 28px">
              <q-icon name="ph ph-sign-out" size="xs" color="negative" />
            </q-item-section>
            <q-item-section class="text-weight-medium">Sign Out</q-item-section>
          </q-item>
        </q-list>
        </div>
        </div>
      </q-menu>
    </q-btn>

    <!-- About System Dialog -->
    <AboutSystemDialog v-if="!isShopScope" v-model="showAboutDialog" />
  </div>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { supabase } from 'src/boot/supabase';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { useAppearance } from 'src/composables/useAppearance';
import AboutSystemDialog from 'src/components/navigation/AboutSystemDialog.vue';
import { useShopLoginGroupsQuery } from 'src/modules/workspace/submodules/auth/composables/useShopLoginGroupsQuery';
import {
  getAppRouteLocation,
  getShopSelectCompanyRouteLocation,
  getShopTypePathFromRoute,
} from 'src/modules/tenant/utils/tenantRouteContext';
import { shopTypeFromPathSegment } from 'src/modules/shop_order/utils/shopRouteTypes';
import {
  formatReleaseDeployedDate,
  formatReleaseVersionLabel,
} from 'src/utils/appReleaseVersion';
import { NOTIFICATIONS_ENABLED as notificationsEnabled } from 'src/modules/workspace/submodules/notifications/notificationsFeature';

type ReleaseVersions = {
  backend_version: string;
  frontend_version: string;
  backend_updated_at: string | null;
  frontend_updated_at: string | null;
};

const showAboutDialog = ref(false);
const releaseVersions = ref<ReleaseVersions | null>(null);
const releaseVersionsLoaded = ref(false);

const props = defineProps<{
  /** When set (shop shell), avoids a separate login-groups RPC. */
  shopLoginGroupCount?: number | null;
}>();

const emit = defineEmits<{
  (e: 'sign-out'): void;
}>();

const authStore = useAuthStore();
const router = useRouter();
const { locale } = useI18n();
const { darkMode, setDarkMode, density, setDensity } = useAppearance();

const isShopScope = computed(() => authStore.scope === 'shop');
const shopLoginShopType = computed(() => {
  if (!isShopScope.value) {
    return null;
  }
  return shopTypeFromPathSegment(
    getShopTypePathFromRoute(router.currentRoute.value) ?? undefined,
  );
});
const { data: shopLoginGroups } = useShopLoginGroupsQuery(
  computed(() =>
    isShopScope.value && props.shopLoginGroupCount == null ? authStore.tenantId : null,
  ),
  computed(() =>
    isShopScope.value && props.shopLoginGroupCount == null ? authStore.user?.email : null,
  ),
  shopLoginShopType,
);
const canSwitchCompany = computed(() => {
  if (!isShopScope.value) {
    return false;
  }
  const count =
    props.shopLoginGroupCount ?? shopLoginGroups.value?.length ?? 0;
  return count > 1;
});

const userName = computed(() => {
  return authStore.user?.fullName || authStore.user?.email?.split('@')[0] || 'User';
});

const userEmail = computed(() => authStore.user?.email ?? '');
const userAvatarUrl = computed(() => {
  return authStore.user?.avatarUrl ?? null;
});

const userInitials = computed(() => {
  const name = userName.value.trim();
  if (!name) return 'U';
  const parts = name.split(/\s+/).filter(Boolean);
  if (parts.length >= 2 && parts[0] && parts[1]) {
    return `${parts[0].charAt(0)}${parts[1].charAt(0)}`.toUpperCase();
  }
  return name.slice(0, 2).toUpperCase();
});

const currentRoleLabel = computed(() => {
  const role = authStore.matchedRole;
  if (!role) return '';
  return role.charAt(0).toUpperCase() + role.slice(1);
});

const contextValue = computed(() => {
  if (authStore.scope === 'shop') {
    return authStore.customerGroup?.name ?? authStore.tenant?.name ?? null;
  }
  return authStore.selectedTenant?.name ?? authStore.tenant?.name ?? null;
});

const toggleDarkMode = () => {
  void setDarkMode(!darkMode.value, authStore.membershipId);
};

const toggleDensity = () => {
  const nextDensity = density.value === 'compact' ? 'comfortable' : 'compact';
  void setDensity(nextDensity, authStore.membershipId);
};

const setLocale = (newLocale: string) => {
  locale.value = newLocale;
  localStorage.setItem('bw_locale', newLocale);
  localStorage.setItem('locale', newLocale);
  document.documentElement.lang = newLocale === 'bn' ? 'bn' : 'en';
};

const onSignOut = () => {
  emit('sign-out');
};

const goSwitchCompany = () => {
  void router.push(getShopSelectCompanyRouteLocation(router.currentRoute.value));
};

const goNotificationPreferences = () => {
  void router.push(
    getAppRouteLocation(
      { name: 'notifications-preferences', params: {}, query: {} },
      authStore.tenantSlug,
    ),
  );
};

const goSystemStandards = () => {
  if (authStore.scope === 'platform') {
    void router.push({ name: 'platform-system-standards' });
    return;
  }
  void router.push(
    getAppRouteLocation(
      { name: 'app-system-standards', params: {}, query: {} },
      authStore.tenantSlug,
    ),
  );
};

const loadReleaseVersions = async () => {
  if (releaseVersionsLoaded.value || isShopScope.value) {
    return;
  }
  releaseVersionsLoaded.value = true;
  const { data, error } = await supabase.rpc('get_app_release_versions');
  if (error || !data?.length) {
    return;
  }
  const row = data[0];
  if (!row?.backend_version && !row?.frontend_version) {
    return;
  }
  releaseVersions.value = {
    backend_version: row.backend_version || 'unknown',
    frontend_version: row.frontend_version || 'unknown',
    backend_updated_at: row.backend_updated_at ?? null,
    frontend_updated_at: row.frontend_updated_at ?? null,
  };
};

</script>

<style scoped>
.user-profile-btn {
  border-radius: 8px;
  padding: 3px 6px;
  border: 1px solid transparent;
  transition: all 0.15s ease-in-out;
}

.user-profile-btn:hover {
  background: color-mix(in srgb, var(--tf-neutral-ink) 5%, transparent);
}

.user-profile-btn__avatar {
  background: var(--tf-theme-primary-soft);
  color: var(--tf-brand-accent);
  font-weight: 700;
  font-size: 11px;
  border: 1px solid color-mix(in srgb, var(--tf-brand-accent) 20%, transparent);
}

.user-profile-dropdown {
  display: flex;
  flex-direction: column;
  min-width: min(300px, calc(100vw - 24px));
  max-width: min(340px, calc(100vw - 24px));
  max-height: min(560px, calc(100dvh - 64px));
  border-radius: 12px;
  overflow: hidden;
  background: var(--tf-neutral-surface);
  border: 1px solid var(--tf-neutral-border);
  box-shadow: 0 12px 32px -4px rgba(0, 0, 0, 0.18);
}

.user-profile-dropdown__header {
  flex-shrink: 0;
  background: var(--tf-neutral-canvas);
  border-bottom: 1px solid var(--tf-neutral-border);
}

.user-profile-dropdown__body {
  flex: 1 1 auto;
  min-height: 0;
  overflow-x: hidden;
  overflow-y: auto;
  overscroll-behavior: contain;
  -webkit-overflow-scrolling: touch;
}

.user-profile-dropdown__name {
  font-size: 13px;
  font-weight: 600;
  color: var(--tf-neutral-ink);
  line-height: 1.3;
}

.user-profile-dropdown__email {
  font-size: 11.5px;
  color: var(--tf-neutral-muted);
  line-height: 1.3;
}

.user-profile-dropdown__releases {
  display: flex;
  flex-direction: column;
  gap: 0.35rem;
  font-variant-numeric: tabular-nums;
}

.user-profile-dropdown__release-row {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  gap: 0.75rem;
  line-height: 1.25;
  font-size: 11px;
}

.user-profile-dropdown__release-kind {
  flex: 0 0 auto;
  font-size: 10px;
  font-weight: 600;
  letter-spacing: 0.04em;
  text-transform: uppercase;
  color: var(--tf-neutral-chrome);
}

.user-profile-dropdown__release-meta {
  display: inline-flex;
  align-items: baseline;
  gap: 0.4rem;
  min-width: 0;
}

.user-profile-dropdown__release-version {
  font-weight: 600;
  font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;
  font-size: 11px;
  color: var(--tf-neutral-ink);
}

.user-profile-dropdown__release-date {
  font-size: 10.5px;
  font-weight: 500;
  color: var(--tf-neutral-muted);
  white-space: nowrap;
}

.user-profile-dropdown__badge {
  display: inline-flex;
  align-items: center;
  font-size: 9.5px;
  font-weight: 700;
  letter-spacing: 0.04em;
  text-transform: uppercase;
  padding: 1.5px 7px;
  border-radius: 999px;
  background: var(--tf-theme-primary-soft);
  color: var(--tf-brand-accent);
  border: 1px solid color-mix(in srgb, var(--tf-brand-accent) 22%, transparent);
}

.dropdown-header {
  font-size: 10px;
  font-weight: 700;
  letter-spacing: 0.08em;
  text-transform: uppercase;
  color: var(--tf-neutral-chrome);
  padding: 8px 14px 2px;
}

.dropdown-item {
  min-height: 34px;
  padding: 4px 12px;
  border-radius: 6px;
  margin: 1px 6px;
  font-size: 13px;
  color: var(--tf-neutral-ink);
  transition: background-color 0.15s ease;
}

.dropdown-item:hover {
  background: color-mix(in srgb, var(--tf-neutral-ink) 4%, transparent);
}

.dropdown-item__icon {
  color: var(--tf-neutral-chrome);
}

.dropdown-item--active {
  background: var(--tf-theme-primary-soft) !important;
  color: var(--tf-brand-accent) !important;
  font-weight: 600;
}

.dropdown-sep {
  background: var(--tf-neutral-border);
  opacity: 0.7;
}
</style>
