<template>
  <q-page class="q-pa-md thrift-category-page">
    <q-card flat class="q-mb-md floating-surface hero-surface shadow-1">
      <q-card-section class="q-py-sm">
        <div class="row items-center justify-between q-col-gutter-sm">
          <div class="col-12 col-sm">
            <div class="text-h6 text-weight-bold">Thrift Categories</div>
            <div class="text-caption text-grey-8">
              Global catalog and tenant-specific categories
            </div>
          </div>
          <div class="col-12 col-sm-auto">
            <q-btn
              color="primary"
              no-caps
              size="sm"
              class="pill-btn slim-btn"
              icon="ph ph-plus"
              label="Add Category"
              @click="openDialog()"
            />
          </div>
        </div>
      </q-card-section>
    </q-card>

    <q-card flat class="floating-surface shadow-1">
      <q-table
        flat
        :rows="categoriesList"
        :columns="columns"
        row-key="id"
        v-model:pagination="tablePagination"
        :rows-per-page-options="[10, 20, 50]"
        :loading="categoriesLoading"
        class="thrift-table"
      >
        <template #body-cell-sl="props">
          <q-td :props="props">
            {{ (tablePagination.page - 1) * tablePagination.rowsPerPage + props.rowIndex + 1 }}
          </q-td>
        </template>
        <template #body-cell-scope="props">
          <q-td :props="props">
            <q-chip
              dense
              square
              :color="props.row.is_global ? 'blue-grey-2' : 'teal-2'"
              text-color="dark"
            >
              {{ props.row.is_global ? 'Global' : 'Tenant' }}
            </q-chip>
          </q-td>
        </template>
        <template #body-cell-actions="props">
          <q-td :props="props" class="text-right q-gutter-x-xs">
            <q-btn
              v-if="!props.row.is_global"
              flat
              round
              dense
              icon="ph ph-pencil-simple"
              color="warning"
              size="sm"
              @click.stop="openDialog(props.row)"
              aria-label="Edit"
            >
              <q-tooltip>Edit</q-tooltip>
            </q-btn>
            <q-btn
              v-if="!props.row.is_global"
              flat
              round
              dense
              icon="ph ph-trash"
              color="negative"
              size="sm"
              @click.stop="confirmDelete(props.row)"
              aria-label="Delete"
            >
              <q-tooltip>Delete</q-tooltip>
            </q-btn>
            <span v-if="props.row.is_global" class="text-caption text-grey-6">Read-only</span>
          </q-td>
        </template>
      </q-table>
    </q-card>

    <q-dialog v-model="dialogOpen" persistent>
      <q-card style="width: 420px; max-width: 95vw" class="floating-surface shadow-2 q-pa-md">
        <q-card-section class="row items-center justify-between q-pb-sm">
          <div class="text-h6 text-weight-bold">
            {{ editingId ? 'Edit Category' : 'New Category' }}
          </div>
          <q-btn flat round dense icon="ph ph-x" v-close-popup aria-label="Close" />
        </q-card-section>
        <q-separator />
        <q-card-section class="q-pt-md q-gutter-md">
          <q-input
            v-model="form.name"
            outlined
            dense
            label="Category Name *"
            class="soft-input"
            :rules="[(val) => !!val || 'Required']"
          />
          <q-input
            v-model="form.description"
            outlined
            dense
            label="Description"
            class="soft-input"
            type="textarea"
            autogrow
          />
        </q-card-section>
        <q-card-section class="row justify-end q-gutter-sm q-pt-sm">
          <q-btn flat no-caps label="Cancel" v-close-popup />
          <q-btn
            color="primary"
            no-caps
            size="sm"
            class="pill-btn slim-btn"
            label="Save"
            @click="save"
          />
        </q-card-section>
      </q-card>
    </q-dialog>

    <q-dialog v-model="deleteConfirmOpen" persistent>
      <q-card style="width: 350px; max-width: 90vw">
        <q-card-section class="row items-center">
          <q-avatar icon="ph ph-warning" color="warning" text-color="white" />
          <span class="q-ml-sm text-weight-bold">Delete Category</span>
        </q-card-section>
        <q-card-section>
          Delete category <strong>{{ selectedRow?.name }}</strong
          >?
        </q-card-section>
        <q-card-actions align="right">
          <q-btn flat label="Cancel" v-close-popup />
          <q-btn color="negative" label="Delete" @click="deleteItem" />
        </q-card-actions>
      </q-card>
    </q-dialog>
  </q-page>
</template>

<script setup lang="ts">
import { ref, computed } from 'vue';
import { useAuthStore } from 'src/modules/workspace/submodules/auth/stores/authStore';
import { useThriftStore } from '../../shared/stores/thriftStore';
import { useThriftCategoriesQuery } from '../../shared/composables/useThriftMasterDataQuery';
import { useQuasar, type QTableColumn } from 'quasar';
import type { ThriftCategory } from '../types';

const $q = useQuasar();
const authStore = useAuthStore();
const thriftStore = useThriftStore();

const tenantIdRef = computed(() => authStore.tenantId ?? 0);
const { data: categoriesData, isLoading: categoriesLoading, refetch: refetchCategories } = useThriftCategoriesQuery(tenantIdRef);

const categoriesList = computed(() => categoriesData.value ?? []);

const dialogOpen = ref(false);
const deleteConfirmOpen = ref(false);
const editingId = ref<number | null>(null);
const selectedRow = ref<ThriftCategory | null>(null);

const form = ref({ name: '', description: '' });

const tablePagination = ref({ page: 1, rowsPerPage: 20 });

const columns: QTableColumn[] = [
  {
    name: 'sl',
    label: 'SL',
    field: 'sl',
    align: 'center',
    sortable: false,
    headerStyle: 'width: 50px',
  },
  {
    name: 'id',
    label: 'ID',
    field: 'id',
    align: 'left',
    sortable: true,
    headerStyle: 'width: 70px',
  },
  { name: 'scope', align: 'left', label: 'Scope', field: 'is_global' },
  { name: 'name', align: 'left', label: 'Name', field: 'name', sortable: true },
  { name: 'description', align: 'left', label: 'Description', field: 'description' },
  { name: 'actions', align: 'right', label: '', field: 'actions' },
];

function openDialog(row?: ThriftCategory) {
  if (row) {
    editingId.value = row.id;
    form.value = { name: row.name, description: row.description || '' };
  } else {
    editingId.value = null;
    form.value = { name: '', description: '' };
  }
  dialogOpen.value = true;
}

async function save() {
  if (!authStore.tenantId || !form.value.name) return;
  $q.loading.show();
  try {
    if (editingId.value) {
      await thriftStore.updateCategory(editingId.value, form.value.name, form.value.description);
      $q.notify({ type: 'positive', message: 'Category updated' });
    } else {
      await thriftStore.createCategory(
        authStore.tenantId,
        form.value.name,
        form.value.description,
        authStore.user?.email || '',
      );
      $q.notify({ type: 'positive', message: 'Category created' });
    }
    await refetchCategories();
    dialogOpen.value = false;
  } catch (err: unknown) {
    $q.notify({ type: 'negative', message: (err as Error).message || 'Save failed' });
  } finally {
    $q.loading.hide();
  }
}

function confirmDelete(row: ThriftCategory) {
  selectedRow.value = row;
  deleteConfirmOpen.value = true;
}

async function deleteItem() {
  if (!selectedRow.value) return;
  $q.loading.show();
  try {
    await thriftStore.deleteCategory(selectedRow.value.id);
    $q.notify({ type: 'positive', message: 'Category deleted' });
    await refetchCategories();
    deleteConfirmOpen.value = false;
    selectedRow.value = null;
  } catch (err: unknown) {
    $q.notify({ type: 'negative', message: (err as Error).message || 'Delete failed' });
  } finally {
    $q.loading.hide();
  }
}
</script>

<style scoped>
.hero-surface {
  border-radius: 16px;
}
.pill-btn {
  border-radius: 8px;
}
.slim-btn {
  min-height: 32px;
}
.soft-input :deep(.q-field__control) {
  border-radius: 12px;
}
</style>
