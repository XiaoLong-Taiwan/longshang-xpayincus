<script setup lang="ts">
import { ref, computed, onMounted, onUnmounted } from 'vue'
import { useI18n } from 'vue-i18n'
import api, { type OperationTask } from '@/api'
import { useRoute } from 'vue-router'
import ListPagination from '@/components/ListPagination.vue'
import { formatDate } from '@/utils/formatters'
import { instanceDetailPath } from '@/utils/app-paths'
const { t, te, locale } = useI18n()
const route = useRoute()
const statuses = ['PENDING', 'PROCESSING', 'REVIEW_REQUIRED', 'COMPLETED', 'FAILED']
const kinds = ['create', 'restore', 'start', 'stop', 'restart', 'rebuild', 'clone', 'recreate', 'change_host']
const sources = ['instance-task', 'restore-task', 'provisioning-job', 'instance-create']
const status = ref('')
const kind = ref('')
const source = ref('')
const search = ref('')
const query = ref('')
const pageSize = 20
function sourceLabel(item: OperationTask) {
  const key = item.id.split(':')[0]
  return sources.includes(key) ? t(`taskCenter.sources.${key}`) : key
}
function applyFilters() {
  query.value = search.value.trim()
  page.value = 1
  items.value = []
  total.value = 0
  void load()
}
function clearFilters() {
  status.value = kind.value = source.value = search.value = ''
  applyFilters()
}
function goPage(target: number) {
  page.value = target
  void load()
}
const items = ref<OperationTask[]>([])
const page = ref(1)
const total = ref(0)
const loading = ref(false)
const error = ref('')
const retrying = ref<number | null>(null)
const retryNotice = ref('')
const showEmpty = computed(() => !loading.value && !error.value && items.value.length === 0)
let timer: ReturnType<typeof setInterval> | undefined
let sequence = 0
function errorMessage(cause: any): string {
  return cause?.response?.data?.error || cause?.response?.data?.message || cause?.message || t('operations.error')
}
async function load(background = false) {
  const request = ++sequence
  const params = {
    page: page.value, pageSize, kind: kind.value || undefined, status: status.value || undefined,
    source: source.value || undefined, search: query.value || undefined
  }
  if (!background) loading.value = true
  if (!background) retryNotice.value = ''
  try {
    let result = await api.operations.tasks(params)
    if (request !== sequence) return
    const lastPage = Math.max(1, Math.ceil(result.total / pageSize))
    if (params.page > lastPage) {
      params.page = lastPage
      result = await api.operations.tasks(params)
      if (request !== sequence) return
    }
    error.value = ''
    items.value = result.items
    total.value = result.total
    page.value = params.page
  } catch (cause: any) {
    if (request === sequence) {
      error.value = errorMessage(cause)
      if (!background) items.value = []
    }
  } finally {
    if (request === sequence) loading.value = false
  }
}
async function retryProvisioning(item: OperationTask) {
  if (!item.instanceId || !item.canRetry || retrying.value !== null || !window.confirm(t('operations.provisioningRetryConfirm'))) return
  retrying.value = item.instanceId
  try {
    await api.instances.retryProvisioning(item.instanceId)
    await load()
    retryNotice.value = t('operations.retrySuccess')
  } catch (cause: any) {
    error.value = errorMessage(cause)
  } finally {
    retrying.value = null
  }
}
function taskError(item: OperationTask): string {
  return item.errorDetail || item.error || item.errorCode || '—'
}
function taskErrorMeta(item: OperationTask): string {
  return item.errorRequestId ? `${t('operations.requestId')}: ${item.errorRequestId}` : ''
}
function taskLabel(group: 'taskKinds' | 'taskStatuses', value: string) {
  if (value === 'REVIEW_REQUIRED') return t('taskCenter.review')
  const key = `operations.${group}.${value.toLowerCase()}`
  return te(key) ? t(key) : value
}
function progress(value: OperationTask['progress']) {
  if (value === null || value === '') return '—'
  return typeof value === 'number' && Number.isFinite(value)
    ? `${Math.min(100, Math.max(0, value))}%` : String(value)
}
let polling = false
onMounted(() => {
  void load()
  timer = setInterval(async () => {
    if (document.hidden || loading.value || polling || retrying.value !== null) return
    polling = true
    try { await load(true) } finally { polling = false }
  }, 5000)
})
onUnmounted(() => { sequence++; if (timer) clearInterval(timer) })
</script>

<template>
  <div class="space-y-5">
    <header class="page-header"><div><h1 class="page-title">{{ t('operations.title') }}</h1><p class="page-description">{{ t('operations.description') }}</p></div><button class="btn btn-secondary" :disabled="loading" @click="load()">{{ t('operations.refresh') }}</button></header>
    <component :is="route.meta.operationsSummary" v-if="route.meta.operationsSummary" />
    <form class="card grid gap-3 p-4 sm:grid-cols-3 xl:grid-cols-6" @submit.prevent="applyFilters">
      <label class="text-sm text-themed-secondary">{{ t('operations.status') }}
        <select v-model="status" class="input mt-1 w-full" @change="applyFilters">
          <option value="">{{ t('operations.all') }}</option>
          <option v-for="value in statuses" :key="value" :value="value">{{ taskLabel('taskStatuses', value) }}</option>
        </select>
      </label>
      <label class="text-sm text-themed-secondary">{{ t('operations.kind') }}
        <select v-model="kind" class="input mt-1 w-full" @change="applyFilters">
          <option value="">{{ t('operations.all') }}</option>
          <option v-for="value in kinds" :key="value" :value="value">{{ taskLabel('taskKinds', value) }}</option>
        </select>
      </label>
      <label class="text-sm text-themed-secondary">{{ t('taskCenter.source') }}
        <select v-model="source" class="input mt-1 w-full" @change="applyFilters">
          <option value="">{{ t('operations.all') }}</option>
          <option v-for="value in sources" :key="value" :value="value">{{ t(`taskCenter.sources.${value}`) }}</option>
        </select>
      </label>
      <label class="text-sm text-themed-secondary sm:col-span-2">{{ t('taskCenter.find') }}
        <input v-model="search" class="input mt-1 w-full" type="search" maxlength="100" @search="applyFilters" />
      </label>
      <div class="flex flex-wrap items-end gap-2">
        <button type="submit" class="btn btn-primary">{{ t('taskCenter.search') }}</button>
        <button type="button" class="btn btn-secondary" @click="clearFilters">{{ t('taskCenter.reset') }}</button>
      </div>
    </form>
    <p v-if="loading" class="text-themed-muted" role="status">{{ t('operations.loading') }}</p>
    <p v-if="error" class="text-red-500" role="alert">{{ error }} <button class="btn btn-secondary ml-2" :disabled="loading" @click="load()">{{ t('operations.retry') }}</button></p>
    <p v-if="retryNotice" class="text-green-600" role="status">{{ retryNotice }}</p>
    <p v-if="showEmpty">{{ t('operations.empty') }}</p>
    <div class="space-y-3 lg:hidden">
      <article v-for="item in items" :key="item.id" class="card p-4 space-y-2 break-words">
        <h2 class="font-semibold">{{ item.name || item.id }}</h2>
        <p class="text-xs text-themed-muted">{{ sourceLabel(item) }} · <code>{{ item.id }}</code></p><p>{{ taskLabel('taskKinds', item.kind) }} · <span :class="{ 'text-amber-600': item.status === 'REVIEW_REQUIRED', 'text-rose-600': item.status === 'FAILED' }">{{ taskLabel('taskStatuses', item.status) }}</span> · {{ progress(item.progress) }}</p>
        <p>{{ t('operations.updated') }}: {{ formatDate(item.updatedAt, locale) }}</p><p v-if="item.error || item.errorDetail || item.errorCode" class="text-red-500">{{ taskError(item) }}</p><p v-if="taskErrorMeta(item)" class="text-xs text-themed-muted">{{ taskErrorMeta(item) }}</p>
        <RouterLink v-if="item.instanceId" :to="instanceDetailPath(item.instanceId)" class="btn btn-secondary">{{ t('operations.instance') }} #{{ item.instanceId }}</RouterLink>
        <button v-if="item.canRetry" class="btn btn-secondary" :disabled="retrying !== null || !!error || loading" @click="retryProvisioning(item)">{{ retrying === item.instanceId ? t('operations.retrying') : t('operations.provisioningRetry') }}</button>
      </article>
    </div>
    <div class="hidden overflow-hidden rounded-xl border border-themed lg:block">
      <table class="w-full table-fixed text-sm">
        <thead>
          <tr>
            <th class="w-[26%] p-3 text-left">{{ t('operations.name') }}</th>
            <th class="w-[18%] p-3 text-left">{{ t('operations.kind') }}</th>
            <th class="w-[18%] p-3 text-left">{{ t('operations.status') }}</th>
            <th class="w-[14%] p-3 text-left">{{ t('operations.progress') }}</th>
            <th class="w-[24%] p-3 text-left">{{ t('operations.result') }}</th>
          </tr>
        </thead>
        <tbody>
          <tr v-for="item in items" :key="item.id" class="border-t border-themed">
            <td class="p-3 break-words">
              {{ item.name || item.id }}
              <span class="block text-xs text-themed-muted">{{ sourceLabel(item) }} · <code>{{ item.id }}</code></span>
              <RouterLink v-if="item.instanceId" class="block underline" :to="instanceDetailPath(item.instanceId)">#{{ item.instanceId }}</RouterLink>
              <time class="block text-xs text-themed-muted">{{ formatDate(item.updatedAt, locale) }}</time>
            </td>
            <td class="p-3 break-words">{{ taskLabel('taskKinds', item.kind) }}</td>
            <td class="p-3 break-words"><span :class="{ 'text-amber-600': item.status === 'REVIEW_REQUIRED', 'text-rose-600': item.status === 'FAILED' }">{{ taskLabel('taskStatuses', item.status) }}</span></td>
            <td class="p-3 break-words">{{ progress(item.progress) }}</td>
            <td class="p-3 break-words">
              {{ taskError(item) }}
              <span v-if="taskErrorMeta(item)" class="mt-1 block text-xs text-themed-muted">{{ taskErrorMeta(item) }}</span>
              <button v-if="item.canRetry" class="btn btn-secondary mt-2" :disabled="retrying !== null || !!error || loading" @click="retryProvisioning(item)">{{ retrying === item.instanceId ? t('operations.retrying') : t('operations.provisioningRetry') }}</button>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
    <ListPagination :page="page" :total="total" :page-size="pageSize" :disabled="loading" @change="goPage" />
  </div>
</template>
