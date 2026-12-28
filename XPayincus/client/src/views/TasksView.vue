<script setup lang="ts">
import { ref, computed, onMounted, onUnmounted, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import api, { type OperationTask } from '@/api'
import { useRoute, useRouter } from 'vue-router'
import ListPagination from '@/components/ListPagination.vue'
import { formatDate } from '@/utils/formatters'
import { instanceDetailPath } from '@/utils/app-paths'
const { t, te, locale } = useI18n()
const route = useRoute()
const router = useRouter()
const routeName = route.name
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
function allowed(value: unknown, options: string[]) {
  return typeof value === 'string' && options.includes(value) ? value : ''
}

function restoreFilters() {
  status.value = allowed(route.query.status, statuses)
  kind.value = allowed(route.query.kind, kinds)
  source.value = allowed(route.query.source, sources)
  const raw = route.query.page
  page.value = typeof raw === 'string' && /^[1-9]\d*$/.test(raw) && Number(raw) <= Math.floor(2147483647 / pageSize) + 1 ? Number(raw) : 1
}

function updateRoute(replace = false) {
  // Free text can include account names and request IDs. Keep it in memory.
  const params: Record<string, string> = {}
  if (status.value) params.status = status.value
  if (kind.value) params.kind = kind.value
  if (source.value) params.source = source.value
  if (page.value > 1) params.page = String(page.value)
  const hostId = route.query.hostId
  if (route.meta.operationsSummary && typeof hostId === 'string' && /^[1-9]\d*$/.test(hostId) && Number(hostId) <= 2147483647) params.hostId = hostId
  const location = { name: routeName, query: params }
  if (router.resolve(location).fullPath === route.fullPath) return false
  if (replace) appliedPath = router.resolve(location).fullPath
  void (replace ? router.replace(location) : router.push(location))
  return true
}

function applyFilters() {
  query.value = search.value.trim()
  page.value = 1
  items.value = []
  total.value = 0
  if (!updateRoute()) void load()
}
function clearFilters() {
  status.value = kind.value = source.value = search.value = ''
  applyFilters()
}
function goPage(target: number) {
  page.value = target
  if (!updateRoute()) void load()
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
let appliedPath = route.fullPath
function errorMessage(cause: any): string {
  return cause?.response?.data?.error || cause?.response?.data?.message || cause?.message || t('operations.error')
}
async function load(background = false) {
  appliedPath = route.fullPath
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
    lastRefresh.value = new Date()
    if (route.name === routeName) updateRoute(true)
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
const lastRefresh = ref<Date>()
const detailId = ref('')
const detail = computed(() => items.value.find(item => item.id === detailId.value))
const dialog = ref<HTMLDialogElement>()
function openDetail(item: OperationTask) {
  detailId.value = item.id
  dialog.value?.showModal()
}
watch(() => route.fullPath, () => {
  if (route.name !== routeName) return
  const previous = [status.value, kind.value, source.value, page.value]
  restoreFilters()
  const current = [status.value, kind.value, source.value, page.value]
  if (previous.every((value, index) => current[index] === value) && appliedPath === route.fullPath) return
  dialog.value?.close()
  void load()
})
let polling = false
onMounted(() => {
  restoreFilters()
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
    <p v-if="lastRefresh" class="text-xs text-themed-muted">{{ t('opsUX.checked', { time: formatDate(lastRefresh, locale) }) }}</p>
    <p v-if="loading" class="text-themed-muted" role="status">{{ t('operations.loading') }}</p>
    <p v-if="error" class="text-red-500" role="alert">{{ error }} <button class="btn btn-secondary ml-2" :disabled="loading" @click="load()">{{ t('operations.retry') }}</button></p>
    <p v-if="retryNotice" class="text-green-600" role="status">{{ retryNotice }}</p>
    <p v-if="showEmpty">{{ t('operations.empty') }}</p>
    <div class="space-y-3 lg:hidden">
      <article v-for="item in items" :key="item.id" class="card p-4 space-y-2 break-words">
        <h2 class="font-semibold">{{ item.name || item.id }}</h2>
        <p class="text-xs text-themed-muted">{{ sourceLabel(item) }} · <code>{{ item.id }}</code></p><p>{{ taskLabel('taskKinds', item.kind) }} · <span :class="{ 'text-amber-600': item.status === 'REVIEW_REQUIRED', 'text-rose-600': item.status === 'FAILED' }">{{ taskLabel('taskStatuses', item.status) }}</span> · {{ progress(item.progress) }}</p>
        <p>{{ t('operations.updated') }}: {{ formatDate(item.updatedAt, locale) }}</p><p v-if="item.error || item.errorDetail || item.errorCode" class="text-red-500">{{ taskError(item) }}</p><p v-if="taskErrorMeta(item)" class="text-xs text-themed-muted">{{ taskErrorMeta(item) }}</p>
        <button class="btn btn-secondary" type="button" @click="openDetail(item)">{{ t('common.details') }}</button>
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
              <button class="btn btn-secondary" type="button" @click="openDetail(item)">{{ t('common.details') }}</button>
        <RouterLink v-if="item.instanceId" class="block underline" :to="instanceDetailPath(item.instanceId)">#{{ item.instanceId }}</RouterLink>
              <time class="block text-xs text-themed-muted">{{ formatDate(item.updatedAt, locale) }}</time>
            </td>
            <td class="p-3 break-words">{{ taskLabel('taskKinds', item.kind) }}</td>
            <td class="p-3 break-words"><span :class="{ 'text-amber-600': item.status === 'REVIEW_REQUIRED', 'text-rose-600': item.status === 'FAILED' }">{{ taskLabel('taskStatuses', item.status) }}</span></td>
            <td class="p-3 break-words">{{ progress(item.progress) }}</td>
            <td class="p-3 break-words">
              <button class="btn btn-secondary mb-2" type="button" @click="openDetail(item)">{{ t('common.details') }}</button>
              <p>{{ taskError(item) }}</p>
              <span v-if="taskErrorMeta(item)" class="mt-1 block text-xs text-themed-muted">{{ taskErrorMeta(item) }}</span>
              <button v-if="item.canRetry" class="btn btn-secondary mt-2" :disabled="retrying !== null || !!error || loading" @click="retryProvisioning(item)">{{ retrying === item.instanceId ? t('operations.retrying') : t('operations.provisioningRetry') }}</button>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
    <dialog ref="dialog" class="m-auto max-h-[85dvh] w-[min(30rem,90vw)] overflow-y-auto rounded-xl border border-themed bg-themed-surface p-5 text-themed [overflow-wrap:anywhere] backdrop:bg-black/50" :aria-label="t('common.details')">
      <template v-if="detail">
        <h2 class="text-lg font-semibold">{{ detail.name || detail.id }}</h2>
        <p class="mt-1 text-sm text-themed-muted">{{ sourceLabel(detail) }} · {{ detail.id }}</p>
        <div class="my-4 grid gap-2 text-sm">
          <div>{{ t('operations.kind') }} · {{ taskLabel('taskKinds', detail.kind) }}</div>
          <div>{{ taskLabel('taskStatuses', detail.status) }} · {{ t('operations.progress') }} {{ progress(detail.progress) }}</div>
          <div>{{ t('common.createdAt') }} · {{ formatDate(detail.createdAt, locale) }}</div>
          <div>{{ t('operations.updated') }} · {{ formatDate(detail.updatedAt, locale) }}</div>
          <div>{{ t('operations.requestId') }} · {{ detail.errorRequestId || '—' }}</div>
          <div v-if="detail.error || detail.errorCode || detail.errorDetail" class="text-rose-600">{{ taskError(detail) }}</div>
        </div>
        <p v-if="detail.canRetry" class="mb-3 text-sm">{{ t('opsUX.retryHint') }}</p>
        <RouterLink v-if="detail.instanceId" class="btn btn-secondary mr-2" :to="instanceDetailPath(detail.instanceId)">{{ t('operations.instance') }} #{{ detail.instanceId }}</RouterLink>
      </template>
      <p v-else class="mb-3">{{ t('opsUX.taskMoved') }}</p>
      <button type="button" class="btn btn-secondary" @click="dialog?.close()">{{ t('common.close') }}</button>
    </dialog>
    <ListPagination :page="page" :total="total" :page-size="pageSize" :disabled="loading" @change="goPage" />
  </div>
</template>
