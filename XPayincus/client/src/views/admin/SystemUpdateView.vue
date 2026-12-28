<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import api from '@/api/admin'
import ListPagination from '@/components/ListPagination.vue'
import { useToast } from '@/stores/toast'
import type { SystemUpdateCheckResult, SystemUpdateTask, VersionMetadata } from '@/types/api'
import { formatBytes, formatDate } from '@/utils/formatters'
import { translateError } from '@/utils/errorHandler'

const { t, locale } = useI18n()
const toast = useToast()
const command = 'bash panel.sh update'
const pageSize = 7
const version = ref<VersionMetadata | null>(null)
const loadingVersion = ref(true)
const versionError = ref('')
const checking = ref(true)
const checkError = ref('')
const check = ref<SystemUpdateCheckResult | null>(null)
const history = ref<Awaited<ReturnType<typeof api.systemUpdate.listTasks>> | null>(null)
const taskPage = ref(1)
const tasksLoading = ref(true)
const tasksError = ref('')
const retryPage = ref(1)
const selectedId = ref<number | null>(null)
const logs = ref('')
const logsLoading = ref(false)
const logsError = ref('')
const starting = ref(false)
const rollingBack = ref(false)
const pendingRollback = ref<{ id: number; updatedAt: string; until: number } | null>(null)
const polling = ref(false)
let timer: number | undefined
let taskSequence = 0
let logSequence = 0
let checkSequence = 0
let versionSequence = 0

const current = computed(() => version.value ?? check.value?.current)
const latest = computed(() => check.value?.latest)
const compose = computed(() => check.value?.updateMode === 'compose' || history.value?.containerDeployment === true)
const selected = computed(() => history.value?.tasks.find(task => task.id === selectedId.value))
const canManage = computed(() => history.value?.canManageUpdates === true && check.value?.canManageUpdates !== false)
const running = computed(() => history.value?.activeTaskId != null || pendingRollback.value !== null)
const busy = computed(() => starting.value || rollingBack.value || running.value)
const hostReady = computed(() =>
  canManage.value && history.value?.containerDeployment === false && !compose.value && !busy.value &&
  !tasksError.value && !tasksLoading.value && !checking.value
)
const canRollback = computed(() => hostReady.value && selected.value?.backupPath &&
  (selected.value.status === 'success' || selected.value.status === 'failed'))
const latestEligible = computed(() => check.value?.updates.some(item => item.version === latest.value?.version))
const alternatives = computed(() => check.value?.updates.filter(item => item.version !== latest.value?.version) ?? [])

// Release discovery, a compatible package and permission to install are separate.
const releaseState = computed(() => {
  if (checking.value) return 'checking'
  if (!check.value?.releaseStatus) return 'failed'
  if (check.value.releaseStatus === 'newer' && check.value.updateMode === 'artifact' && !latestEligible.value) {
    return 'missing'
  }
  return check.value.releaseStatus
})
const releaseHint = computed(() => {
  switch (releaseState.value) {
    case 'failed': return check.value?.updateMode === 'git' ? t('panelUpdate.gitFailed') : t('panelUpdate.checkFailed')
    case 'invalid': return t('panelUpdate.invalid')
    case 'empty': return t('panelUpdate.empty')
    case 'missing': return t('panelUpdate.missing')
    default: return ''
  }
})
const failedUpdate = computed(() => {
  if (busy.value || tasksError.value || tasksLoading.value || taskPage.value !== 1) return null
  const latestTask = history.value?.tasks[0]
  return latestTask?.status === 'failed' ? latestTask : null
})
const canInstall = computed(() => hostReady.value && check.value?.repositoryAvailable === true &&
  check.value.releaseStatus === 'newer' && check.value.updateAvailable)

function taskClass(status: SystemUpdateTask['status']) {
  if (status === 'success') return 'badge-success'
  if (status === 'failed') return 'badge-error'
  return 'badge-warning'
}

async function loadVersion() {
  const request = ++versionSequence
  loadingVersion.value = true
  versionError.value = ''
  try {
    const result = await api.systemUpdate.getVersion()
    if (request === versionSequence) version.value = result.version
  } catch (error) {
    if (request === versionSequence) {
      version.value = null
      versionError.value = translateError(error)
    }
  } finally {
    if (request === versionSequence) loadingVersion.value = false
  }
}

async function checkUpdates() {
  const request = ++checkSequence
  checking.value = true
  checkError.value = ''
  check.value = null
  try {
    const result = await api.systemUpdate.check()
    if (request !== checkSequence) return
    check.value = result
    version.value = result.current
    if (!result.canManageUpdates) clearLogs()
  } catch (error) {
    if (request === checkSequence) checkError.value = translateError(error)
  } finally {
    if (request === checkSequence) checking.value = false
  }
}

function clearLogs() {
  logSequence++
  logsLoading.value = false
  logs.value = ''
  logsError.value = ''
}

async function loadLogs() {
  const id = selected.value?.id
  if (!id || !canManage.value) return clearLogs()
  const request = ++logSequence
  logsLoading.value = true
  logsError.value = ''
  try {
    const result = await api.systemUpdate.getTaskLogs(id)
    if (request === logSequence && id === selected.value?.id && canManage.value) logs.value = result.logs
  } catch (error) {
    if (request === logSequence) {
      logs.value = ''
      logsError.value = translateError(error)
    }
  } finally {
    if (request === logSequence) logsLoading.value = false
  }
}

async function selectTask(id: number | null) {
  if (selectedId.value !== id) clearLogs()
  selectedId.value = id
  await loadLogs()
}

async function loadTasks(page = taskPage.value, background = false, preferredId = selectedId.value): Promise<void> {
  const request = ++taskSequence
  const wasRunning = running.value
  if (!background) tasksLoading.value = true
  try {
    const result = await api.systemUpdate.listTasks({ page, pageSize })
    if (request !== taskSequence) return
    const last = Math.max(1, Math.ceil(result.total / pageSize))
    if (page > last) return loadTasks(last)
    const pending = pendingRollback.value
    if (pending) {
      const target = result.tasks.find(task => task.id === pending.id)
      if (result.activeTaskId === pending.id || (target && target.updatedAt !== pending.updatedAt)) {
        pendingRollback.value = null
      } else if (Date.now() >= pending.until) {
        pendingRollback.value = null
        toast.warning(t('panelUpdate.rollbackUnconfirmed'))
      }
    }
    history.value = result
    tasksError.value = ''
    taskPage.value = page
    const id = background ? selectedId.value : preferredId
    const next = result.tasks.find(task => task.id === id)?.id ?? result.tasks[0]?.id ?? null
    if (wasRunning && !running.value) {
      void loadVersion()
      void checkUpdates()
    }
    if (!canManage.value) {
      clearLogs()
      selectedId.value = next
    } else if (!background || next !== selectedId.value || !running.value || result.activeTaskId === next) {
      await selectTask(next)
    }
  } catch (error) {
    if (request === taskSequence) {
      retryPage.value = page
      tasksError.value = translateError(error)
    }
  } finally {
    if (request === taskSequence) tasksLoading.value = false
  }
}

async function startUpdate(target: string) {
  if (!canInstall.value || !check.value?.updates.some(item => item.version === target)) return
  if (!window.confirm(t('panelUpdate.startConfirm', { version: target }))) return
  starting.value = true
  try {
    const response = await api.systemUpdate.start(target)
    toast.success(t('panelUpdate.started'))
    await loadTasks(1, false, response.task.id)
  } catch (error) {
    toast.error(t('panelUpdate.startFailed') + ' ' + translateError(error))
    await loadTasks()
  } finally {
    starting.value = false
  }
}

async function rollback() {
  const task = selected.value
  if (!task || !canRollback.value || !window.confirm(t('panelUpdate.rollbackConfirm', { id: task.id }))) return
  rollingBack.value = true
  try {
    await api.systemUpdate.rollback(task.id)
    // systemd may accept the request before the worker has claimed the old task.
    pendingRollback.value = { id: task.id, updatedAt: task.updatedAt, until: Date.now() + 30_000 }
    toast.success(t('panelUpdate.rollbackStarted'))
    await loadTasks()
  } catch (error) {
    toast.error(t('panelUpdate.rollbackFailed') + ' ' + translateError(error))
    await loadTasks()
  } finally {
    rollingBack.value = false
  }
}

function refresh() {
  void loadVersion()
  void checkUpdates()
  void loadTasks()
}

async function copyCommand() {
  try {
    await navigator.clipboard.writeText(command)
    toast.success(t('common.copied'))
  } catch {
    toast.error(t('common.copyFailed'))
  }
}

onMounted(() => {
  refresh()
  timer = window.setInterval(async () => {
    if (document.hidden || !running.value || polling.value || tasksLoading.value || logsLoading.value) return
    polling.value = true
    try { await loadTasks(taskPage.value, true) } finally { polling.value = false }
  }, 5000)
})

onUnmounted(() => {
  taskSequence++
  checkSequence++
  versionSequence++
  logSequence++
  window.clearInterval(timer)
})
</script>

<template>
  <div class="kawaii-page space-y-6 animate-fade-in">
    <header class="page-header">
      <div>
        <h1 class="page-title">{{ t('panelUpdate.title') }}</h1>
        <p class="page-description">{{ t('panelUpdate.description') }}</p>
      </div>
      <div class="flex flex-wrap gap-2">
        <button class="btn btn-secondary" :disabled="checking || tasksLoading || loadingVersion || starting || rollingBack" @click="refresh">{{ t('common.refresh') }}</button>
        <button class="btn btn-primary" :disabled="checking || busy" @click="checkUpdates">
          {{ checking ? t('panelUpdate.status.checking') : t('panelUpdate.check') }}
        </button>
      </div>
    </header>

    <section v-if="failedUpdate" class="card space-y-2 p-5 text-sm">
      <p>{{ t('opsUX.updateFailed') }}</p>
      <a href="#update-history" class="underline" @click="selectTask(failedUpdate?.id ?? null)">{{ t('panelUpdate.history') }}</a>
    </section>
    <section v-else-if="!busy && !tasksError && !tasksLoading && history && releaseState === 'newer' && canManage && (compose || canInstall)" class="card space-y-3 p-5 text-sm">
      <h2 class="font-semibold text-themed">{{ t('opsUX.updateSteps') }}</h2>
      <ol class="list-decimal space-y-2 pl-5 text-themed-secondary">
        <li>{{ t('opsUX.updateBackup') }} <RouterLink class="underline" :to="{ name: 'admin-panel-backups' }">{{ t('panelBackup.title') }}</RouterLink></li>
        <li>{{ t(compose ? 'opsUX.updateCompose' : 'opsUX.updateNative') }}</li>
        <li>{{ t('opsUX.updateVerify') }}</li>
      </ol>
    </section>
    <section v-if="compose" class="card flex flex-col gap-3 p-5 text-sm">
      <p>{{ t('opsUX.composeMode') }}</p>
      <div v-if="!busy && canManage && releaseState === 'newer' && !tasksError && !tasksLoading && !failedUpdate" class="flex flex-wrap items-center gap-3">
        <code class="break-all rounded-lg bg-themed-secondary px-3 py-2">{{ command }}</code>
        <button class="btn btn-secondary btn-sm" @click="copyCommand">{{ t('common.copy') }}</button>
      </div>
    </section>
    <p v-if="history && !canManage" class="text-sm text-themed-muted">{{ t('panelUpdate.limited') }}</p>
    <p v-if="busy" role="status" class="text-sm text-amber-700 dark:text-amber-400">{{ starting || rollingBack ? t('panelUpdate.starting') : t('panelUpdate.running') }}</p>

    <section class="grid gap-4 xl:grid-cols-2">
      <div class="card min-w-0 space-y-5 p-5">
        <div>
          <h2 class="text-sm font-medium text-themed-muted">{{ t('panelUpdate.currentVersion') }}</h2>
          <p class="mt-1 break-all text-3xl font-semibold tabular-nums text-themed">{{ current?.version || (loadingVersion ? t('common.loading') : '—') }}</p>
        </div>
        <div v-if="versionError && !current" role="alert" class="space-y-2 text-sm text-rose-600 dark:text-rose-400">
          <p>{{ t('panelUpdate.versionError') }} {{ versionError }}</p>
          <button class="btn btn-sm btn-secondary" @click="loadVersion">{{ t('common.retry') }}</button>
        </div>
        <dl class="grid grid-cols-1 gap-4 text-sm sm:grid-cols-2">
          <div><dt>{{ t('panelUpdate.gitTag') }}</dt><dd class="break-all font-mono">{{ current?.gitTag || '—' }}</dd></div>
          <div><dt>{{ t('panelUpdate.commit') }}</dt><dd class="break-all font-mono">{{ current?.gitCommit || '—' }}</dd></div>
          <div><dt>{{ t('panelUpdate.builtAt') }}</dt><dd>{{ formatDate(current?.buildTime, locale) }}</dd></div>
          <div><dt>{{ t('panelUpdate.deployedAt') }}</dt><dd>{{ formatDate(current?.deployedAt, locale) }}</dd></div>
        </dl>
        <div class="border-t border-themed pt-4">
          <h3 class="text-sm font-medium text-themed">{{ t('panelUpdate.releaseNotes') }}</h3>
          <ul v-if="current?.changelog.length" class="mt-2 list-disc space-y-1 break-words pl-5 text-sm text-themed-muted">
            <li v-for="(line, index) in current.changelog" :key="index">{{ line }}</li>
          </ul>
          <p v-else class="mt-2 text-sm text-themed-muted">{{ t('panelUpdate.noNotes') }}</p>
        </div>
      </div>
      <div class="card min-w-0 space-y-5 p-5" :aria-busy="checking">
        <div class="flex flex-wrap items-start justify-between gap-3">
          <div>
            <h2 class="text-sm font-medium text-themed-muted">{{ t('panelUpdate.latestVersion') }}</h2>
            <p class="mt-1 break-all text-3xl font-semibold tabular-nums text-themed">{{ latest?.version || '—' }}</p>
          </div>
          <span role="status" class="badge" :class="{
            'badge-success': releaseState === 'current',
            'badge-error': releaseState === 'failed' || releaseState === 'invalid',
            'badge-warning': ['empty', 'missing', 'newer'].includes(releaseState)
          }">{{ t(`panelUpdate.status.${releaseState}`) }}</span>
        </div>
        <div v-if="releaseHint" class="space-y-2 text-sm text-themed-muted" role="status">
          <p>{{ releaseHint }} {{ checkError }}</p>
          <button class="btn btn-secondary btn-sm" :disabled="busy" @click="checkUpdates">{{ t('common.retry') }}</button>
        </div>
        <template v-if="latest">
          <dl class="grid gap-4 text-sm sm:grid-cols-2">
            <div v-if="latest.commit"><dt>{{ t('panelUpdate.commit') }}</dt><dd class="break-all font-mono">{{ latest.commit }}</dd></div>
            <div><dt>{{ t('panelUpdate.publishedAt') }}</dt><dd>{{ formatDate(latest.date, locale) }}</dd></div>
          </dl>
          <div class="border-t border-themed pt-4">
            <h3 class="text-sm font-medium text-themed">{{ t('panelUpdate.releaseNotes') }}</h3>
            <ul v-if="latest.changelog.length" class="mt-2 max-h-56 list-disc space-y-1 overflow-y-auto break-words pl-5 text-sm text-themed-muted">
              <li v-for="(line, index) in latest.changelog" :key="index">{{ line }}</li>
            </ul>
            <p v-else class="mt-2 text-sm text-themed-muted">{{ t('panelUpdate.noNotes') }}</p>
          </div>
          <p v-if="check?.updateMode === 'git'" class="text-sm text-themed-muted">{{ t('panelUpdate.gitMode') }}</p>
          <div v-else-if="!compose" class="space-y-2 border-t border-themed pt-4">
            <div class="flex flex-wrap items-center justify-between gap-2 text-sm">
              <h3 class="font-medium text-themed">{{ t('panelUpdate.manifest') }}</h3>
              <span class="text-xs text-themed-muted">{{ latest.ota.manifestAvailable ? t('panelUpdate.verified') : t('panelUpdate.missingManifest') }}</span>
            </div>
            <div v-for="artifact in latest.ota.artifacts" :key="artifact.name" class="space-y-1 break-all rounded-lg bg-themed-secondary px-3 py-2 text-xs text-themed-muted">
              <div class="font-medium text-themed">{{ artifact.name }}</div>
              <div>{{ artifact.platform }}/{{ artifact.arch }} · {{ artifact.size ? formatBytes(artifact.size) : '—' }}</div>
              <code>SHA256 {{ artifact.sha256 }}</code>
            </div>
          </div>
          <button v-if="latestEligible && canManage && !compose" class="btn btn-primary w-full" :disabled="!canInstall" @click="startUpdate(latest.version)">
            {{ t('panelUpdate.install', { version: latest.version }) }}
          </button>
        </template>
      </div>
    </section>

    <section v-if="!compose && alternatives.length" class="card divide-y divide-themed">
      <h2 class="p-5 text-lg font-semibold text-themed">{{ t('panelUpdate.otherVersions') }}</h2>
      <div v-for="item in alternatives" :key="item.version" class="flex flex-col gap-3 p-5 md:flex-row md:items-start md:justify-between">
        <div class="min-w-0 break-words">
          <div class="font-mono font-semibold text-themed">{{ item.version }}</div>
          <div class="mt-1 text-xs text-themed-muted">{{ formatDate(item.date, locale) }} {{ item.commit }}</div>
          <ul v-if="item.changelog.length" class="mt-2 list-disc space-y-1 pl-5 text-sm text-themed-muted">
            <li v-for="(line, index) in item.changelog.slice(0, 6)" :key="index">{{ line }}</li>
          </ul>
        </div>
        <button v-if="canManage" class="btn btn-secondary shrink-0" :disabled="!canInstall" @click="startUpdate(item.version)">
          {{ t('panelUpdate.install', { version: item.version }) }}
        </button>
      </div>
    </section>

    <section id="update-history" class="grid gap-4 xl:grid-cols-[minmax(300px,440px)_minmax(0,1fr)]">
      <div class="card min-w-0 overflow-hidden" :aria-busy="tasksLoading">
        <div class="flex flex-wrap items-center justify-between gap-3 border-b border-themed px-5 py-4">
          <h2 class="text-lg font-semibold text-themed">{{ t('panelUpdate.history') }}</h2>
          <button class="btn btn-sm btn-secondary" :disabled="tasksLoading" @click="loadTasks()">{{ t('common.refresh') }}</button>
        </div>
        <div v-if="tasksError" role="alert" class="space-y-2 p-5 text-sm text-rose-600 dark:text-rose-400">
          <p>{{ t('panelUpdate.taskError') }} {{ tasksError }}</p>
          <button class="btn btn-secondary btn-sm" :disabled="tasksLoading" @click="loadTasks(retryPage)">{{ t('common.retry') }}</button>
        </div>
        <p v-else-if="tasksLoading && !history" role="status" class="p-5 text-sm text-themed-muted">{{ t('common.loading') }}</p>
        <p v-else-if="!history?.total" class="p-5 text-sm text-themed-muted">{{ t('panelUpdate.noTasks') }}</p>
        <template v-else>
          <div class="divide-y divide-themed">
            <button v-for="task in history.tasks" :key="task.id"
              class="block w-full space-y-1 border-l-2 px-5 py-3 text-left hover:bg-themed-hover"
              :class="selectedId === task.id ? 'border-primary-500 bg-themed-hover' : 'border-transparent'"
              :aria-pressed="selectedId === task.id" :disabled="tasksLoading" @click="selectTask(task.id)">
              <span class="flex flex-wrap items-center justify-between gap-2">
                <span class="break-all font-mono text-sm font-medium text-themed">#{{ task.id }} {{ task.fromVersion || '—' }} → {{ task.targetVersion }}</span>
                <span class="badge" :class="taskClass(task.status)">{{ t(`panelUpdate.taskStatus.${task.status}`) }}</span>
              </span>
              <span class="block break-words text-xs text-themed-muted">{{ task.startedByUsername || '—' }} · {{ formatDate(task.createdAt, locale) }}</span>
              <span v-if="task.errorMessage" class="block break-words text-xs text-rose-600 dark:text-rose-400">{{ task.errorMessage }}</span>
            </button>
          </div>
          <ListPagination class="border-t border-themed px-4" :page="taskPage" :page-size="pageSize" :total="history.total"
            :disabled="tasksLoading || rollingBack" @change="loadTasks($event)" />
        </template>
      </div>

      <div v-if="canManage && selected && !tasksError" class="card min-w-0 overflow-hidden">
        <div class="flex flex-wrap items-center justify-between gap-3 border-b border-themed px-5 py-4">
          <h2 class="text-lg font-semibold text-themed">{{ t('panelUpdate.logs') }} #{{ selected.id }}</h2>
          <div class="flex flex-wrap gap-2">
            <button class="btn btn-secondary btn-sm" :disabled="logsLoading" @click="loadLogs">{{ logsLoading ? t('common.loading') : t('common.refresh') }}</button>
            <button v-if="!compose && selected.backupPath && ['success', 'failed'].includes(selected.status)" class="btn btn-danger btn-sm" :disabled="!canRollback" @click="rollback">{{ t('panelUpdate.rollback') }}</button>
          </div>
        </div>
        <div v-if="logsError" role="alert" class="space-y-2 p-5 text-sm text-rose-600 dark:text-rose-400">
          <p>{{ t('panelUpdate.logError') }} {{ logsError }}</p>
          <button class="btn btn-secondary btn-sm" @click="loadLogs">{{ t('common.retry') }}</button>
        </div>
        <pre v-else tabindex="0" class="m-4 max-h-[600px] min-h-48 overflow-auto whitespace-pre-wrap break-all rounded-lg bg-gray-950 p-4 font-mono text-xs leading-5 text-gray-100" :aria-busy="logsLoading">{{ logs || (logsLoading ? t('common.loading') : t('panelUpdate.noLogs')) }}</pre>
      </div>
    </section>
  </div>
</template>

<style scoped>
dt {
  color: var(--kawaii-muted);
  font-size: 0.75rem;
  margin-bottom: 0.25rem;
}
</style>
