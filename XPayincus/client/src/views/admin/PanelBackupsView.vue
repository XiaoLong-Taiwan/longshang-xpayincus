<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import api from '@/api/admin'
import SensitiveVerificationModal from '@/components/SensitiveVerificationModal.vue'
import LoadingSpinner from '@/components/LoadingSpinner.vue'
import { useToast } from '@/stores/toast'
import { formatBytes, formatDate } from '@/utils/formatters'
import clientPackage from '../../../package.json'

type BackupList = Awaited<ReturnType<typeof api.admin.panelBackups.list>>
type Backup = BackupList['backups'][number]
const { t, locale } = useI18n()
const toast = useToast()
const backups = ref<Backup[]>([])
const taskStatus = ref<BackupList['task']['status']>('idle')
const loading = ref(true)
const refreshing = ref(false)
const loadError = ref(false)
const lastChecked = ref<Date>()
const creating = ref(false)
const downloadingId = ref<string | null>(null)
// A browser request is observable here. Saving, verification and rehearsal happen offline.
const requestedDownloads = ref(new Set<string>())
const showVerification = ref(false)
const showPassphrase = ref(false)
const passphrase = ref('')
const passphraseConfirm = ref('')
const verificationComplete = ref(false)
let pollTimer: number | null = null
let refreshVersion = 0
let disposed = false

const canStart = computed(() => !loading.value && !loadError.value && taskStatus.value !== 'running' &&
  !creating.value && !showVerification.value && !showPassphrase.value)
const mismatch = computed(() => !!passphraseConfirm.value && passphrase.value !== passphraseConfirm.value)
const canCreate = computed(() => verificationComplete.value && showPassphrase.value && !creating.value &&
  taskStatus.value !== 'running' && Array.from(passphrase.value).length >= 16 &&
  passphrase.value.length <= 1024 && passphrase.value === passphraseConfirm.value)

const releaseTag = `v${clientPackage.version}`
const repository = 'https://github.com/XiaoLong-Taiwan/longshang-xpayincus'
const releaseFiles = `${repository}/releases/download/${releaseTag}`
const guideUrl = `${repository}/blob/${releaseTag}/XPayincus/deploy/compose/PANEL_BACKUP.md`
const recoverySteps = [
  { labelKey: 'panelBackup.checksum', command: 'sha256sum --check --strict xpb.py.sha256' },
  { labelKey: 'panelBackup.verify', command: 'python3 xpb.py verify backup.xpb' },
  { labelKey: 'panelBackup.rehearse', command: 'python3 xpb.py rehearse backup.xpb' },
  { labelKey: 'panelBackup.extract', command: 'python3 xpb.py extract backup.xpb ./recovered-panel' }
]

function clearPassphrase() {
  passphrase.value = ''
  passphraseConfirm.value = ''
  verificationComplete.value = false
  showPassphrase.value = false
}

function stopPolling() {
  if (pollTimer !== null) window.clearTimeout(pollTimer)
  pollTimer = null
}

async function refresh() {
  if (disposed || refreshing.value || creating.value) return
  stopPolling()
  const version = ++refreshVersion
  refreshing.value = true
  try {
    const { backups: records, task } = await api.admin.panelBackups.list()
    if (disposed || version !== refreshVersion) return
    const wasRunning = taskStatus.value === 'running'
    backups.value = records
    taskStatus.value = task.status
    lastChecked.value = new Date()
    loadError.value = false
    if (wasRunning && task.status === 'success') {
      // The task can finish between reading the directory and assembling the API response.
      if (task.backup && !records.some(item => item.id === task.backup?.id)) {
        backups.value = [task.backup, ...records].slice(0, 7)
      }
      toast.success(t('panelBackup.statuses.success'))
    }
    if (wasRunning && task.status === 'failed') toast.error(t('panelBackup.statuses.failed'))
  } catch {
    if (!disposed && version === refreshVersion) loadError.value = true
  } finally {
    if (!disposed && version === refreshVersion) {
      loading.value = false
      refreshing.value = false
      pollTimer = window.setTimeout(refresh, taskStatus.value === 'running' ? 5000 : 15000)
    }
  }
}

function startCreate() {
  if (canStart.value) showVerification.value = true
}

function onVerified() {
  if (disposed || !showVerification.value) return
  showVerification.value = false
  if (taskStatus.value === 'running') {
    toast.info(t('panelBackup.statuses.running'))
    return
  }
  verificationComplete.value = true
  showPassphrase.value = true
}

async function createBackup() {
  if (disposed || !canCreate.value) return
  // A read issued before this POST must not reset the new task to the old status.
  stopPolling()
  refreshVersion++
  refreshing.value = false
  creating.value = true
  try {
    const request = api.admin.panelBackups.create(passphrase.value)
    passphrase.value = ''
    passphraseConfirm.value = ''
    await request
    if (disposed) return
    taskStatus.value = 'running'
    toast.success(t('panelBackup.started'))
  } catch (error) {
    if (disposed) return
    const expired = (error as { code?: string } | null)?.code === 'VERIFICATION_REQUIRED'
    toast.error(expired ? t('panelBackup.verificationExpired') : t('panelBackup.createFailed'))
  } finally {
    clearPassphrase()
    creating.value = false
    if (!disposed) void refresh()
  }
}

async function downloadBackup(backup: Backup) {
  if (disposed || downloadingId.value) return
  downloadingId.value = backup.id
  try {
    const { token } = await api.admin.panelBackups.createDownloadToken(backup.id)
    if (disposed) return
    const file = await api.admin.panelBackups.download(token)
    if (disposed) return
    const anchor = document.createElement('a')
    const url = URL.createObjectURL(file)
    try {
      anchor.href = url
      anchor.download = `panel-backup-${backup.id}.xpb`
      document.body.appendChild(anchor)
      anchor.click()
      requestedDownloads.value.add(backup.id)
    } finally {
      anchor.remove()
      URL.revokeObjectURL(url)
    }
  } catch {
    if (!disposed) toast.error(t('panelBackup.downloadFailed'))
  } finally {
    downloadingId.value = null
  }
}

onMounted(() => { void refresh() })
onUnmounted(() => {
  disposed = true
  stopPolling()
  clearPassphrase()
})
</script>

<template>
  <div class="kawaii-page space-y-5">
    <header class="flex flex-wrap items-start justify-between gap-4">
      <div>
        <h1 class="page-title">{{ t('panelBackup.title') }}</h1>
        <p class="page-description max-w-3xl">{{ t('panelBackup.description') }}</p>
      </div>
      <button class="btn btn-primary" :disabled="!canStart" @click="startCreate">
        {{ t('panelBackup.createEncrypted') }}
      </button>
    </header>

    <section class="card p-5" aria-labelledby="backup-files">
      <div class="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h2 id="backup-files" class="text-base font-semibold text-themed">{{ t('panelBackup.files') }}</h2>
          <p class="mt-1 text-sm text-themed-muted">{{ t('panelBackup.retention') }}</p>
        </div>
        <button class="btn btn-secondary" :disabled="refreshing || creating" @click="refresh">
          {{ loadError ? t('common.retry') : t('common.refresh') }}
        </button>
      </div>
      <div v-if="loadError" role="alert" class="mt-4 rounded-lg bg-amber-500/10 p-3 text-sm text-amber-700 dark:text-amber-300">
        {{ t('panelBackup.loadFailed') }}
        <span v-if="lastChecked">{{ t('panelBackup.lastChecked', { time: formatDate(lastChecked, locale) }) }}</span>
      </div>
      <div v-else-if="taskStatus !== 'idle'" class="mt-4 text-sm" role="status">
        <span :class="['badge', taskStatus === 'success' ? 'badge-success' : taskStatus === 'failed' ? 'badge-error' : 'badge-warning']">
          {{ t(`panelBackup.statuses.${taskStatus}`) }}
        </span>
      </div>
      <div v-if="loading" class="flex items-center justify-center gap-2 py-8 text-sm text-themed-muted" role="status">
        <LoadingSpinner size="sm" /> {{ t('common.loading') }}
      </div>
      <ul v-else-if="backups.length" class="mt-3 divide-y divide-themed">
        <li v-for="backup in backups" :key="backup.id" class="flex flex-wrap items-center justify-between gap-3 py-4">
          <div class="min-w-0">
            <time class="font-medium text-themed" :datetime="backup.createdAt">{{ formatDate(backup.createdAt, locale) }}</time>
            <p class="mt-1 break-all font-mono text-xs text-themed-muted">panel-backup-{{ backup.id }}.xpb</p>
            <div class="mt-1 text-sm text-themed-secondary">{{ formatBytes(backup.size) }} · AES-256-GCM</div>
            <ol class="mt-2 flex list-decimal flex-wrap gap-x-6 gap-y-1 pl-4 text-xs text-themed-muted" role="status">
              <li>{{ t('opsUX.backupCreated') }}</li>
              <li>{{ t(requestedDownloads.has(backup.id) ? 'opsUX.downloadStarted' : 'opsUX.downloadUnknown') }}</li>
              <li>{{ t('opsUX.verifyUnknown') }}</li>
              <li>{{ t('opsUX.drillUnknown') }}</li>
            </ol>
          </div>
          <button
            class="btn btn-secondary"
            :disabled="!!downloadingId"
            :aria-label="t('panelBackup.download') + ' ' + backup.id"
            @click="downloadBackup(backup)"
          >
            {{ downloadingId === backup.id ? t('panelBackup.downloading') : t('panelBackup.download') }}
          </button>
        </li>
      </ul>
      <div v-else-if="!loadError && taskStatus !== 'running'" class="py-8 text-center text-sm text-themed-muted" role="status">
        {{ t('panelBackup.empty') }}
      </div>
    </section>

    <section class="card space-y-3 p-5" aria-labelledby="backup-recovery">
      <h2 id="backup-recovery" class="text-base font-semibold text-themed">{{ t('panelBackup.recovery') }}</h2>
      <p class="text-sm text-themed-secondary">{{ t('opsUX.backupHint') }}</p>
      <p class="text-sm text-themed-secondary">{{ t('panelBackup.preparation') }}</p>
      <p class="text-sm text-themed-secondary">{{ t('panelBackup.instructions', { version: releaseTag }) }}</p>
      <div class="flex flex-wrap gap-2">
        <a :href="`${releaseFiles}/xpb.py`" class="btn btn-secondary btn-sm" target="_blank" rel="noopener noreferrer">xpb.py</a>
        <a :href="`${releaseFiles}/xpb.py.sha256`" class="btn btn-secondary btn-sm" target="_blank" rel="noopener noreferrer">xpb.py.sha256</a>
        <a :href="guideUrl" class="btn btn-ghost btn-sm" target="_blank" rel="noopener noreferrer">{{ t('panelBackup.guide') }}</a>
      </div>
      <ol class="grid gap-4 text-sm text-themed-secondary xl:grid-cols-2">
        <li v-for="(step, index) in recoverySteps" :key="step.labelKey" class="min-w-0">
          <p>{{ index + 1 }}. {{ t(step.labelKey) }}</p>
          <code class="mt-2 block select-all break-all rounded-lg bg-themed-secondary p-3 text-xs text-themed">{{ step.command }}</code>
        </li>
      </ol>
    </section>

    <SensitiveVerificationModal
      v-if="showVerification"
      :show="showVerification"
      operation-type="backup_panel"
      @close="showVerification = false"
      @verified="onVerified"
    />
    <Teleport to="body">
      <div v-if="showPassphrase" class="modal-overlay">
        <div class="modal-backdrop" @click="!creating && clearPassphrase()" />
        <form
          v-dialog-focus
          class="modal-content max-w-lg"
          aria-labelledby="backup-passphrase-title"
          aria-describedby="backup-passphrase-hint"
          @submit.prevent="createBackup"
          @keydown.esc.stop.prevent="!creating && clearPassphrase()"
        >
          <div class="modal-header">
            <h2 id="backup-passphrase-title" class="modal-title">{{ t('panelBackup.setPassphrase') }}</h2>
          </div>
          <div class="modal-body space-y-4">
            <p id="backup-passphrase-hint" class="text-sm text-themed-secondary">{{ t('panelBackup.passphraseHint') }}</p>
            <label class="block text-sm text-themed-secondary">
              {{ t('panelBackup.passphrase') }}
              <input v-model="passphrase" :disabled="creating" type="password" autocomplete="new-password" minlength="16" maxlength="1024" autofocus required class="input mt-1 w-full" />
            </label>
            <label class="block text-sm text-themed-secondary">
              {{ t('panelBackup.confirm') }}
              <input v-model="passphraseConfirm" :disabled="creating" :aria-invalid="mismatch" type="password" autocomplete="new-password" minlength="16" maxlength="1024" required class="input mt-1 w-full" />
            </label>
            <p v-if="mismatch" class="text-sm text-red-600 dark:text-red-400" role="alert">{{ t('panelBackup.mismatch') }}</p>
            <p v-if="taskStatus === 'running'" class="text-sm text-themed-secondary" role="status">{{ t('panelBackup.statuses.running') }}</p>
          </div>
          <div class="modal-footer">
            <button type="button" class="btn btn-secondary" :disabled="creating" @click="clearPassphrase">{{ t('common.cancel') }}</button>
            <button type="submit" class="btn btn-primary" :disabled="!canCreate">
              {{ creating ? t('panelBackup.creating') : t('panelBackup.create') }}
            </button>
          </div>
        </form>
      </div>
    </Teleport>
  </div>
</template>
