<template>
  <div class="role-grant-matrix">
    <q-banner v-if="pageError" class="bg-negative text-white q-mb-sm" rounded role="alert">
      {{ pageError }}
    </q-banner>

    <div v-if="loading" class="row justify-center q-my-md">
      <q-spinner-dots size="40px" color="primary" />
    </div>

    <div v-else-if="groupedActions.length === 0" class="text-center text-grey-6 q-py-lg">
      No enabled modules for this tenant. Add modules under Settings → Module Features first.
    </div>

    <div v-else class="row q-col-gutter-sm">
      <div v-for="mod in groupedActions" :key="mod.displayKey" class="col-12 col-md-6">
        <q-card flat bordered class="full-height">
          <q-card-section class="q-py-sm">
            <div class="row items-center no-wrap q-gutter-sm">
              <div class="col min-width-0">
                <div class="text-subtitle2 text-weight-bold">{{ mod.displayTitle }}</div>
                <div class="text-caption text-grey-6">Module key: {{ mod.grantModuleKey }}</div>
              </div>
              <div class="col-auto row items-center q-gutter-xs">
                <q-btn
                  flat
                  dense
                  no-caps
                  size="sm"
                  color="positive"
                  label="All on"
                  :ripple="false"
                  :disable="isSectionBusy(mod.displayKey) || isSectionFullyAllowed(mod)"
                  @click="emit('set-section-grants', mod, true)"
                />
                <q-btn
                  flat
                  dense
                  no-caps
                  size="sm"
                  color="grey-8"
                  label="All off"
                  :ripple="false"
                  :disable="isSectionBusy(mod.displayKey) || isSectionFullyDenied(mod)"
                  @click="emit('set-section-grants', mod, false)"
                />
                <q-spinner v-if="isSectionBusy(mod.displayKey)" size="xs" color="primary" />
              </div>
            </div>
          </q-card-section>

          <q-separator />

          <q-card-section class="q-py-xs q-pt-none">
            <q-list dense separator>
              <q-item v-for="act in mod.actions" :key="act.action" class="q-py-xs">
                <q-item-section>
                  <q-item-label class="text-weight-medium text-capitalize">
                    {{ act.action }}
                  </q-item-label>
                  <q-item-label v-if="act.description" caption class="text-grey-6">
                    {{ act.description }}
                  </q-item-label>
                </q-item-section>

                <q-item-section side>
                  <q-toggle
                    :model-value="isAllowed(act.module_key, act.action)"
                    color="positive"
                    :disable="
                      savingMap[act.module_key + ':' + act.action] || isSectionBusy(mod.displayKey)
                    "
                    @update:model-value="
                      (val) => emit('toggle-grant', act.module_key, act.action, val)
                    "
                  >
                    <q-spinner
                      v-if="savingMap[act.module_key + ':' + act.action]"
                      size="xs"
                      color="positive"
                    />
                  </q-toggle>
                </q-item-section>
              </q-item>
            </q-list>
          </q-card-section>
        </q-card>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import type { GrantDisplayGroup } from '../utils/grantDisplayGroups';

interface Props {
  loading: boolean;
  pageError: string | null;
  groupedActions: GrantDisplayGroup[];
  savingMap: Record<string, boolean>;
  isAllowed: (moduleKey: string, action: string) => boolean;
  isSectionBusy: (displayKey: string) => boolean;
  isSectionFullyAllowed: (mod: GrantDisplayGroup) => boolean;
  isSectionFullyDenied: (mod: GrantDisplayGroup) => boolean;
}

defineProps<Props>();

const emit = defineEmits<{
  (e: 'toggle-grant', moduleKey: string, action: string, allowed: boolean): void;
  (e: 'set-section-grants', mod: GrantDisplayGroup, allowed: boolean): void;
}>();
</script>