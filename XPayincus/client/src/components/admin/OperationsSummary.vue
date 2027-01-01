<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import { useI18n } from 'vue-i18n'
import api from '@/api/admin'
import { useAuthStore } from '@/stores/auth'
import type { HostAgentStatus, HostWithDetails, SystemUpdateTask } from '@/types/api'
import { formatDate } from '@/utils/formatters'
import { agentStatusIndicator } from '@/components/host/agent-status'

const { t, locale } = useI18n()
const route = useRoute()
const auth = useAuthStore()
const update = ref<SystemUpdateTask>()
const containerDeployment = ref<boolean>()
const backup = ref<Awaited<ReturnType<typeof api.admin.panelBackups.list>>>()
const search = ref('')
const hosts = ref<HostWithDetails[]>([])
const page = ref(1)
const pages = ref(1)
const searching = ref(false)
const searched = ref(false)
const searchError = ref(false)
const checkedHost = ref<number>()
const checkedName = ref('')
const agent = ref<HostAgentStatus | null>()
const queriedAt = ref<Date>()
const info = computed(() => agentStatusIndicator(agent.value ?? null))
const loading = ref(false)
const checking = ref(false)
const updateFailed = ref(false)
const backupFailed = ref(false)
const agentFailed = ref(false)
const updated = ref<Date>()
let timer: ReturnType<typeof setInterval> | undefined
let controller: AbortController | undefined
let searchSequence = 0

async function loadActiveUpdate() {
  const response = await api.systemUpdate.listTasks({ page: 1, pageSize: 1 })
  const { tasks, activeTaskId } = response
  containerDeployment.value = response.containerDeployment
  // A rollback reuses the original task, which may be on a much older page.
  if (activeTaskId != null && tasks[0]?.id !== activeTaskId) return (await api.systemUpdate.getTask(activeTaskId)).task
  return tasks[0]
}

async function loadSummary() {
  if (loading.value || !auth.isAdmin) return
  loading.value = true
  const [updates, backups] = await Promise.allSettled([loadActiveUpdate(), api.admin.panelBackups.list()])
  updateFailed.value = updates.status === 'rejected'
  if (updates.status === 'fulfilled') update.value = updates.value
  const result = backups.status === 'fulfilled' ? backups.value : undefined
  backupFailed.value = !result?.task?.status || !Array.isArray(result.backups)
  backup.value = backupFailed.value ? undefined : result
  updated.value = new Date()
  loading.value = false
}

function resetHost() {
  controller?.abort()
  controller = undefined
  checking.value = false
  agent.value = undefined
  checkedHost.value = undefined
  checkedName.value = ''
  queriedAt.value = undefined
  agentFailed.value = false
}

function clearSearch() {
  searchSequence++
  hosts.value = []
  searching.value = searched.value = searchError.value = false
  resetHost()
}

async function findHosts(target = 1) {
  const term = search.value.trim()
  if (!auth.isAdmin) return
  clearSearch()
  const request = searchSequence
  if (/^[1-9]\d*$/.test(term) && Number(term) <= 2147483647) {
    await inspectHost(Number(term))
    return
  }
  searching.value = true
  try {
    const result = await api.hosts.list({ page: target, pageSize: 8, search: term })
    if (request !== searchSequence) return
    hosts.value = result.hosts
    page.value = result.page
    pages.value = result.totalPages
    searched.value = true
  } catch {
    if (request === searchSequence) searchError.value = true
  } finally {
    if (request === searchSequence) searching.value = false
  }
}

async function inspectHost(id: number) {
  if (!auth.isAdmin || !Number.isSafeInteger(id) || id <= 0 || id > 2147483647) return
  if (checkedHost.value !== id) resetHost()
  controller?.abort()
  const request = new AbortController()
  controller = request
  checking.value = true
  checkedHost.value = id
  try {
    const response = await api.hosts.getAgentStatus(id, request.signal)
    if (request.signal.aborted || !auth.isAdmin) return
    if (response.host.id !== id) throw new Error()
    checkedName.value = response.host.name
    agent.value = response.agent
    queriedAt.value = new Date()
    agentFailed.value = false
  } catch {
    if (!request.signal.aborted) agentFailed.value = true
  } finally {
    if (!request.signal.aborted) checking.value = false
  }
}

watch(() => route.query.hostId, value => {
  clearSearch()
  if (typeof value === 'string' && /^[1-9]\d*$/.test(value) && Number(value) <= 2147483647) {
    search.value = value
    void inspectHost(Number(value))
  }
}, { immediate: true })

onMounted(() => {
  void loadSummary()
  timer = setInterval(() => {
    if (document.hidden) return
    void loadSummary()
    if (checkedHost.value && !checking.value && ['pending', 'delivered'].includes(agent.value?.upgrade?.status || '')) {
      void inspectHost(checkedHost.value)
    }
  }, 15000)
})
onBeforeUnmount(() => {
  clearSearch()
  clearInterval(timer)
})
</script>

<template>
  <section v-if="auth.isAdmin" class="space-y-3 [overflow-wrap:anywhere]">
    <div class="flex flex-wrap items-center justify-between gap-3 text-sm">
      <RouterLink v-if="route.name === 'admin-tasks'" class="btn btn-secondary" :to="{ name: 'admin-operations' }">{{ t('opsUX.title') }}</RouterLink>
      <h2 v-else class="text-lg font-semibold">{{ t('opsUX.infrastructure') }}</h2>
      <span v-if="updated" class="text-themed-muted">{{ t('opsUX.checked', { time: formatDate(updated, locale) }) }}</span>
    </div>
    <div class="grid gap-3 md:grid-cols-2 xl:grid-cols-3">
      <div class="card min-w-0 space-y-2 p-4">
        <RouterLink class="font-semibold underline" :to="{ name: 'admin-system-update' }">{{ t('taskCenter.panel') }}</RouterLink>
        <p v-if="updateFailed" role="alert" class="text-sm text-rose-600">{{ t('operations.error') }} <button class="underline" @click="loadSummary">{{ t('operations.retry') }}</button></p>
        <template v-else>
          <p v-if="containerDeployment !== undefined" class="text-sm">{{ containerDeployment ? 'Docker Compose' : t('opsUX.native') }}</p>
          <template v-if="update">
            <p class="text-sm">#{{ update.id }} · {{ update.targetVersion }} · {{ t(`taskCenter.${update.status}`) }}</p>
            <p class="text-xs text-themed-muted">{{ formatDate(update.updatedAt, locale) }}</p>
          </template>
          <p v-else class="text-sm text-themed-muted">{{ t(loading ? 'common.loading' : 'taskCenter.idle') }}</p>
        </template>
      </div>
      <div class="card min-w-0 space-y-2 p-4">
        <RouterLink class="font-semibold underline" :to="{ name: 'admin-panel-backups' }">{{ t('taskCenter.backup') }}</RouterLink>
        <p v-if="backupFailed" role="alert" class="text-sm text-rose-600">{{ t('operations.error') }} <button class="underline" @click="loadSummary">{{ t('operations.retry') }}</button></p>
        <template v-else-if="backup">
          <p class="text-sm">{{ t(`taskCenter.${backup.task.status}`) }}</p>
          <p class="text-sm">{{ t('opsUX.lastBackup') }} · {{ backup.backups.length ? formatDate(backup.backups[0].createdAt, locale) : '—' }}</p>
          <p class="text-xs leading-5 text-themed-muted">{{ t('opsUX.unverified') }}</p>
        </template>
        <p v-else class="text-sm text-themed-muted">{{ t('common.loading') }}</p>
      </div>
      <div class="card min-w-0 space-y-2 p-4 md:col-span-2 xl:col-span-1">
        <RouterLink class="font-semibold underline" :to="{ name: 'admin-my-hosts' }">{{ t('taskCenter.agent') }}</RouterLink>
        <form class="flex flex-wrap items-center gap-2" @submit.prevent="findHosts()">
          <input v-model="search" type="search" maxlength="100" :aria-label="t('opsUX.hostSearch')" :placeholder="t('opsUX.hostSearch')" class="input min-w-0 flex-1" @input="clearSearch" />
          <button class="btn btn-secondary" :disabled="searching">{{ t(searching ? 'common.loading' : 'taskCenter.inspect') }}</button>
        </form>
        <p v-if="searchError" role="alert" class="text-sm text-rose-600">{{ t('operations.error') }}</p>
        <p v-else-if="searched && !hosts.length" role="status" class="text-sm">{{ t('common.noSearchResults') }}</p>
        <div v-if="hosts.length" class="grid gap-1 text-sm">
          <button v-for="item in hosts" :key="item.id" class="min-h-11 rounded-lg border border-themed p-2 text-left" :aria-pressed="item.id === checkedHost" @click="inspectHost(item.id)">
            {{ item.name }} #{{ item.id }} · {{ item.location || '—' }} · {{ t(`opsUX.${item.status}`) }}
          </button>
          <div v-if="pages > 1" class="flex flex-wrap items-center justify-between gap-2">
            <button class="btn btn-secondary" :disabled="page <= 1" @click="findHosts(page - 1)">{{ t('operations.previous') }}</button>
            {{ page }} / {{ pages }}
            <button class="btn btn-secondary" :disabled="page >= pages" @click="findHosts(page + 1)">{{ t('operations.next') }}</button>
          </div>
        </div>
        <p v-if="checking" role="status" class="text-sm">{{ t('common.loading') }}</p>
        <p v-if="agentFailed" role="alert" class="text-sm text-rose-600">{{ t('admin.hosts.agentStatusLoadFailed') }}
          <button v-if="checkedHost" :disabled="checking" class="underline" @click="inspectHost(checkedHost)">{{ t('common.retry') }}</button>
        </p>
        <div v-if="agent !== undefined && checkedHost" class="space-y-2 text-sm" role="status">
          <RouterLink :to="{ name: 'admin-my-host-detail', params: { id: checkedHost } }" class="underline">{{ checkedName }} #{{ checkedHost }}</RouterLink>
          <p>{{ agentFailed ? t('opsUX.staleData') + ' · ' : '' }}{{ t(info.key) }}</p>
          <p v-if="agent">{{ agent.upgrade ? t(`admin.hosts.agentUpgradeState_${agent.upgrade.status}`, { version: agent.upgrade.targetVersion }) : t('taskCenter.noUpgrade') }}</p>
          <p class="text-xs text-themed-muted">{{ t('opsUX.heartbeat') }} · {{ agent?.lastSeenAt ? formatDate(agent.lastSeenAt, locale) : '—' }}</p>
          <p class="text-xs text-themed-muted">{{ t('opsUX.checked', { time: formatDate(queriedAt, locale) }) }}</p>
        </div>
      </div>
    </div>
  </section>
</template>
