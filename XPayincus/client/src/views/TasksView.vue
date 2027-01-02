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
    <header class="page-header">
      <div class="min-w-0">
        <h1 class="page-title">{{ t('operations.title') }}</h1>
        <p class="page-description">{{ t('operations.description') }}</p>
      </div>
      <button class="btn btn-secondary shrink-0" :disabled="loading" @click="load()">{{ t('operations.refresh') }}</button>
    </header>
    <component :is="route.meta.operationsSummary" v-if="route.meta.operationsSummary" />
    <form class="card space-y-4 p-4 sm:p-5" @submit.prevent="applyFilters">
      <div>
        <h2 class="text-sm font-semibold text-themed">{{ t('common.filter') }}</h2>
        <p class="mt-1 text-xs text-themed-muted">{{ t('taskCenter.find') }}</p>
      </div>
      <div class="grid gap-3 sm:grid-cols-2 xl:grid-cols-12">
        <label class="grid min-w-0 gap-1 text-sm text-themed-secondary xl:col-span-2">{{ t('operations.status') }}
          <select v-model="status" class="input w-full" @change="applyFilters">
            <option value="">{{ t('operations.all') }}</option>
            <option v-for="value in statuses" :key="value" :value="value">{{ taskLabel('taskStatuses', value) }}</option>
          </select>
        </label>
        <label class="grid min-w-0 gap-1 text-sm text-themed-secondary xl:col-span-2">{{ t('operations.kind') }}
          <select v-model="kind" class="input w-full" @change="applyFilters">
            <option value="">{{ t('operations.all') }}</option>
            <option v-for="value in kinds" :key="value" :value="value">{{ taskLabel('taskKinds', value) }}</option>
          </select>
        </label>
        <label class="grid min-w-0 gap-1 text-sm text-themed-secondary xl:col-span-2">{{ t('taskCenter.source') }}
          <select v-model="source" class="input w-full" @change="applyFilters">
            <option value="">{{ t('operations.all') }}</option>
            <option v-for="value in sources" :key="value" :value="value">{{ t(`taskCenter.sources.${value}`) }}</option>
          </select>
        </label>
        <label class="grid min-w-0 gap-1 text-sm text-themed-secondary sm:col-span-2 xl:col-span-4">{{ t('taskCenter.find') }}
          <input v-model="search" class="input w-full" type="search" maxlength="100" @search="applyFilters" />
        </label>
        <div class="flex min-w-0 flex-wrap items-end justify-end gap-2 sm:col-span-2 xl:col-span-2">
          <button type="submit" class="btn btn-primary flex-1 sm:flex-none">{{ t('taskCenter.search') }}</button>
          <button type="button" class="btn btn-secondary flex-1 sm:flex-none" @click="clearFilters">{{ t('taskCenter.reset') }}</button>
        </div>
      </div>
    </form>
    <div class="flex flex-wrap items-center justify-between gap-2 text-xs text-themed-muted">
      <p v-if="lastRefresh">{{ t('opsUX.checked', { time: formatDate(lastRefresh, locale) }) }}</p>
      <p v-if="total > 0">{{ t('listControls.total', { count: total }) }}</p>
    </div>
    <p v-if="loading" class="card p-4 text-themed-muted" role="status">{{ t('operations.loading') }}</p>
    <p v-if="error" class="card border-rose-500/40 p-4 text-rose-600" role="alert">{{ error }} <button class="btn btn-secondary ml-2" :disabled="loading" @click="load()">{{ t('operations.retry') }}</button></p>
    <p v-if="retryNotice" class="card border-green-500/40 p-4 text-green-600" role="status">{{ retryNotice }}</p>
    <p v-if="showEmpty" class="card p-8 text-center text-themed-muted">{{ t('operations.empty') }}</p>
    <div class="space-y-3 lg:hidden">
      <article v-for="item in items" :key="item.id" class="card space-y-4 p-4 break-words">
        <header class="flex items-start justify-between gap-3">
          <div class="min-w-0">
            <h2 class="truncate font-semibold text-themed">{{ item.name || item.id }}</h2>
            <p class="mt-1 break-all text-xs text-themed-muted">{{ sourceLabel(item) }} · <code>{{ item.id }}</code></p>
          </div>
          <span class="badge shrink-0" :class="item.status === 'FAILED' ? 'badge-error' : item.status === 'REVIEW_REQUIRED' ? 'badge-warning' : 'badge-muted'">{{ taskLabel('taskStatuses', item.status) }}</span>
        </header>
        <dl class="grid grid-cols-2 gap-3 border-y border-themed py-3 text-sm">
          <div><dt class="text-xs text-themed-muted">{{ t('operations.kind') }}</dt><dd class="mt-1 text-themed">{{ taskLabel('taskKinds', item.kind) }}</dd></div>
          <div><dt class="text-xs text-themed-muted">{{ t('operations.progress') }}</dt><dd class="mt-1 text-themed">{{ progress(item.progress) }}</dd></div>
          <div class="col-span-2"><dt class="text-xs text-themed-muted">{{ t('operations.updated') }}</dt><dd class="mt-1 text-themed">{{ formatDate(item.updatedAt, locale) }}</dd></div>
        </dl>
        <div class="space-y-1 text-sm">
          <p class="text-xs text-themed-muted">{{ t('operations.result') }}</p>
          <p :class="{ 'text-rose-600': item.error || item.errorDetail || item.errorCode }">{{ taskError(item) }}</p>
          <p v-if="taskErrorMeta(item)" class="text-xs text-themed-muted">{{ taskErrorMeta(item) }}</p>
        </div>
        <div class="flex flex-wrap gap-2 border-t border-themed pt-3">
          <button class="btn btn-secondary" type="button" @click="openDetail(item)">{{ t('common.details') }}</button>
          <RouterLink v-if="item.instanceId" :to="instanceDetailPath(item.instanceId)" class="btn btn-secondary">{{ t('operations.instance') }} #{{ item.instanceId }}</RouterLink>
          <button v-if="item.canRetry" class="btn btn-secondary" :disabled="retrying !== null || !!error || loading" @click="retryProvisioning(item)">{{ retrying === item.instanceId ? t('operations.retrying') : t('operations.provisioningRetry') }}</button>
        </div>
      </article>
    </div>
    <div class="hidden overflow-hidden rounded-xl border border-themed bg-themed-surface lg:block">
      <table class="w-full table-fixed text-sm">
        <colgroup>
          <col class="w-[28%]" />
          <col class="w-[14%]" />
          <col class="w-[15%]" />
          <col class="w-[13%]" />
          <col class="w-[18%]" />
          <col class="w-[12%]" />
        </colgroup>
        <thead>
          <tr class="border-b border-themed bg-themed-surface">
            <th scope="col" class="p-4 text-left font-medium text-themed-muted">{{ t('operations.name') }}</th>
            <th scope="col" class="p-4 text-left font-medium text-themed-muted">{{ t('operations.kind') }}</th>
            <th scope="col" class="p-4 text-left font-medium text-themed-muted">{{ t('operations.status') }}</th>
            <th scope="col" class="p-4 text-left font-medium text-themed-muted">{{ t('operations.progress') }}</th>
            <th scope="col" class="p-4 text-left font-medium text-themed-muted">{{ t('operations.result') }}</th>
            <th scope="col" class="p-4 text-right font-medium text-themed-muted">{{ t('common.actions') }}</th>
          </tr>
        </thead>
        <tbody>
          <tr v-for="item in items" :key="item.id" class="border-t border-themed align-top transition-colors hover:bg-themed-surface">
            <td class="p-4">
              <p class="truncate font-medium text-themed">{{ item.name || item.id }}</p>
              <p class="mt-1 break-all text-xs text-themed-muted">{{ sourceLabel(item) }} · <code>{{ item.id }}</code></p>
              <div class="mt-2 flex flex-wrap items-center gap-x-3 gap-y-1 text-xs text-themed-muted">
                <RouterLink v-if="item.instanceId" class="underline underline-offset-2" :to="instanceDetailPath(item.instanceId)">#{{ item.instanceId }}</RouterLink>
                <time>{{ formatDate(item.updatedAt, locale) }}</time>
              </div>
            </td>
            <td class="p-4 text-themed">{{ taskLabel('taskKinds', item.kind) }}</td>
            <td class="p-4"><span class="badge" :class="item.status === 'FAILED' ? 'badge-error' : item.status === 'REVIEW_REQUIRED' ? 'badge-warning' : 'badge-muted'">{{ taskLabel('taskStatuses', item.status) }}</span></td>
            <td class="p-4 whitespace-nowrap text-themed">{{ progress(item.progress) }}</td>
            <td class="p-4">
              <p :class="{ 'text-rose-600': item.error || item.errorDetail || item.errorCode }">{{ taskError(item) }}</p>
              <span v-if="taskErrorMeta(item)" class="mt-1 block text-xs text-themed-muted">{{ taskErrorMeta(item) }}</span>
            </td>
            <td class="p-4"><div class="flex flex-wrap justify-end gap-2"><button class="btn btn-secondary btn-sm" type="button" @click="openDetail(item)">{{ t('common.details') }}</button><button v-if="item.canRetry" class="btn btn-secondary btn-sm" :disabled="retrying !== null || !!error || loading" @click="retryProvisioning(item)">{{ retrying === item.instanceId ? t('operations.retrying') : t('operations.provisioningRetry') }}</button></div></td>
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
