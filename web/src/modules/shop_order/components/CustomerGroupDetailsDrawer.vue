<template>
  <AppResizableOverlayPanel
    :model-value="modelValue"
    storage-key="shop_order.access-group-details-width"
    :default-width="440"
    :min-width="360"
    :max-width="640"
    :aria-label="$t('shop_admin.access_group_details')"
    @update:model-value="$emit('update:modelValue', $event)"
  >
    <div class="access-side-panel column no-wrap full-height">
      <div class="access-side-panel__header row items-center q-pa-md shrink-0">
        <div
          class="accent-swatch q-mr-sm"
          :style="{ backgroundColor: group?.accent_color || 'var(--tf-theme-primary)' }"
        />
        <div class="col min-width-0">
          <div class="text-overline text-primary">{{ $t('shop_admin.access_group_details') }}</div>
          <div class="text-subtitle1 text-weight-bold text-grey-9 ellipsis">
            {{ group?.name }}
          </div>
        </div>
        <q-btn
          flat
          round
          dense
          icon="ph ph-x"
          color="grey-7"
          :aria-label="$t('shop_admin.cancel')"
          @click="$emit('update:modelValue', false)"
        />
      </div>

      <q-separator />

      <div class="access-side-panel__body col scroll q-pa-md">
        <div class="text-subtitle2 text-weight-bold text-grey-9 q-mb-sm">
          {{ $t('shop_admin.members') }}
        </div>

        <div v-if="membersQuery.isLoading.value" class="q-gutter-y-sm">
          <q-skeleton v-for="n in 3" :key="n" type="rect" height="56px" class="rounded-borders" />
        </div>

        <div
          v-else-if="sortedMembers.length === 0"
          class="column items-center text-center q-pa-lg text-grey-6"
        >
          <q-icon name="ph ph-users" size="32px" color="grey-5" class="q-mb-sm" />
          <div>{{ $t('shop_admin.no_members') }}</div>
        </div>

        <q-list v-else bordered separator class="rounded-borders">
          <q-item v-for="member in sortedMembers" :key="member.id" class="q-py-sm">
            <q-item-section>
              <q-item-label class="text-weight-medium text-grey-9">
                {{ member.name }}
              </q-item-label>
              <q-item-label caption class="text-grey-7">{{ member.email }}</q-item-label>
              <q-item-label caption class="text-capitalize">{{ member.role }}</q-item-label>
            </q-item-section>
            <q-item-section side>
              <span
                class="status-chip"
                :class="member.is_active ? 'status-chip--active' : 'status-chip--inactive'"
              >
                {{ member.is_active ? $t('shop_admin.active') : $t('shop_admin.inactive') }}
              </span>
            </q-item-section>
          </q-item>
        </q-list>
      </div>
    </div>
  </AppResizableOverlayPanel>
</template>

<script setup lang="ts">
import { computed } from 'vue';
import AppResizableOverlayPanel from 'src/components/ui/AppResizableOverlayPanel.vue';
import { useCustomerMembersQuery } from 'src/modules/people/submodules/customer/composables/useCustomerQuery';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';

const props = defineProps<{
  modelValue: boolean;
  group: { id: number; name: string; accent_color: string | null } | null;
}>();

defineEmits<{
  (e: 'update:modelValue', value: boolean): void;
}>();

const customerGroupId = computed(() =>
  props.modelValue && props.group?.id ? props.group.id : null,
);

const authStore = useAuthStore();
const booksTenantId = computed(() => {
  const t = authStore.selectedTenant;
  if (!t) return null;
  return t.parent_id ?? t.id;
});

const membersQuery = useCustomerMembersQuery(booksTenantId, customerGroupId);
const members = computed(() => membersQuery.data.value ?? []);

const sortedMembers = computed(() =>
  [...members.value].sort((a, b) => {
    const byName = a.name.localeCompare(b.name);
    return byName !== 0 ? byName : a.email.localeCompare(b.email);
  }),
);
</script>

<style scoped>
.access-side-panel {
  height: 100%;
  min-height: 0;
}

.accent-swatch {
  width: 14px;
  height: 14px;
  border-radius: 4px;
  flex-shrink: 0;
}

.status-chip {
  display: inline-flex;
  align-items: center;
  padding: 2px 8px;
  border-radius: 999px;
  font-size: 11px;
  font-weight: 600;
  letter-spacing: 0.02em;
}

.status-chip--active {
  background: #ecfdf3;
  color: #067647;
}

.status-chip--inactive {
  background: #f2f4f7;
  color: #475467;
}
</style>
