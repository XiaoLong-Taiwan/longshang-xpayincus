<script setup lang="ts">
import { onBeforeUnmount, onMounted, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import api from '@/api/admin'
import type { HostAgentStatus, SystemUpdateTask } from '@/types/api'
import { formatDate } from '@/utils/formatters'

const { t, locale } = useI18n()
const update = ref<SystemUpdateTask>()
const backup = ref<Awaited<ReturnType<typeof api.admin.panelBackups.list>>>()
const host = ref<number | ''>('')
const checkedHost = ref<number>()
const agent = ref<HostAgentStatus | null>()
const loading = ref(false)
const checking = ref(false)
const updateFailed = ref(false)
const backupFailed = ref(false)
const agentFailed = ref(false)
let timer: ReturnType<typeof setInterval> | undefined
let controller: AbortController | undefined

async function loadActiveUpdate() {
  const { tasks, activeTaskId } = await api.systemUpdate.listTasks({ page: 1, pageSize: 1 })
  // A rollback reuses the original task, which may be on a much older page.
  if (activeTaskId != null && tasks[0]?.id !== activeTaskId) {
    return (await api.systemUpdate.getTask(activeTaskId)).task
  }
  return tasks[0]
}

async function loadSummary() {
  if (loading.value) return
  loading.value = true
  const [updates, backups] = await Promise.allSettled([
    loadActiveUpdate(), api.admin.panelBackups.list()
  ])
  updateFailed.value = updates.status === 'rejected'
  backupFailed.value = backups.status === 'rejected'
  if (updates.status === 'fulfilled') update.value = updates.value
  if (backups.status === 'fulfilled') backup.value = backups.value
  loading.value = false
}

async function inspectHost() {
  const id = Number(host.value)
  if (!Number.isSafeInteger(id) || id <= 0 || checking.value) return
  const request = new AbortController()
  controller = request
  checking.value = true
  agentFailed.value = false
  if (checkedHost.value !== id) agent.value = undefined
  checkedHost.value = id
  try {
    const response = await api.hosts.getAgentStatus(id, request.signal)
    if (!request.signal.aborted) agent.value = response.agent
  } catch {
    if (!request.signal.aborted) agentFailed.value = true
  } finally {
    checking.value = false
  }
}

onMounted(() => {
  void loadSummary()
  timer = setInterval(() => {
    if (document.hidden) return
    void loadSummary()
    if (host.value === checkedHost.value && ['pending', 'delivered'].includes(agent.value?.upgrade?.status || '')) {
      void inspectHost()
    }
  }, 15000)
})
onBeforeUnmount(() => {
  controller?.abort()
  clearInterval(timer)
})
</script>

<template>
  <section class="grid gap-3 lg:grid-cols-3">
    <div class="card space-y-2 p-4">
      <RouterLink class="font-semibold underline" :to="{ name: 'admin-system-update' }">{{ t('taskCenter.panel') }}</RouterLink>
      <p v-if="updateFailed" role="alert" class="text-sm text-rose-600">{{ t('operations.error') }} <button class="underline" @click="loadSummary">{{ t('operations.retry') }}</button></p>
      <template v-else-if="update">
        <p class="text-sm">#{{ update.id }} · {{ update.targetVersion }} · {{ t(`taskCenter.${update.status}`) }}</p>
        <p class="text-xs text-themed-muted">{{ formatDate(update.updatedAt, locale) }}</p>
      </template>
      <p v-else class="text-sm text-themed-muted">{{ t(loading ? 'common.loading' : 'taskCenter.idle') }}</p>
    </div>
    <div class="card space-y-2 p-4">
      <RouterLink class="font-semibold underline" :to="{ name: 'admin-panel-backups' }">{{ t('taskCenter.backup') }}</RouterLink>
      <p v-if="backupFailed" role="alert" class="text-sm text-rose-600">{{ t('operations.error') }} <button class="underline" @click="loadSummary">{{ t('operations.retry') }}</button></p>
      <template v-else-if="backup">
        <p class="text-sm">{{ t(`taskCenter.${backup.task.status}`) }}</p>
        <p v-if="backup.task.startedAt || backup.backups.length" class="text-xs text-themed-muted">{{ formatDate(backup.task.startedAt || backup.backups[0]?.createdAt, locale) }}</p>
      </template>
      <p v-else class="text-sm text-themed-muted">{{ t('common.loading') }}</p>
    </div>
    <div class="card space-y-2 p-4">
      <RouterLink class="font-semibold underline" :to="{ name: 'admin-my-hosts' }">{{ t('taskCenter.agent') }}</RouterLink>
      <form class="flex flex-wrap items-center gap-2" @submit.prevent="inspectHost">
        <input v-model.number="host" type="number" min="1" max="2147483647" required :aria-label="t('taskCenter.host')" :placeholder="t('taskCenter.host')" class="input min-w-0 flex-1" />
        <button class="btn btn-secondary" :disabled="checking">{{ t(checking ? 'common.loading' : 'taskCenter.inspect') }}</button>
      </form>
      <p v-if="agentFailed" role="alert" class="text-sm text-rose-600">{{ t('admin.hosts.agentStatusLoadFailed') }}</p>
      <p v-else-if="agent !== undefined" class="text-sm" role="status">
        <RouterLink :to="{ name: 'admin-my-host-detail', params: { id: checkedHost } }" class="underline">#{{ checkedHost }}</RouterLink>
        · {{ agent?.upgrade ? t(`admin.hosts.agentUpgradeState_${agent.upgrade.status}`, { version: agent.upgrade.targetVersion }) : t(agent ? 'taskCenter.noUpgrade' : 'taskCenter.noAgent') }}
      </p>
    </div>
  </section>
</template>
