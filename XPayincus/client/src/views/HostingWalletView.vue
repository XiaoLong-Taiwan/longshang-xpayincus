<script setup lang="ts">
import { ref, onMounted, computed } from 'vue'
import { RouterLink } from 'vue-router'
import { useI18n } from 'vue-i18n'
import api from '@/api'
import { useToast } from '@/stores/toast'
import { useAuthStore } from '@/stores/auth'
import { useConfigStore } from '@/stores/config'
import WithdrawalProgress from '@/components/WithdrawalProgress.vue'
import { ticketsPath } from '@/utils/app-paths'
import { formatMoney as formatAmount } from '@/utils/formatters'
import UserAvatar from '@/components/UserAvatar.vue'
import { getVipBadgeInlineStyle, normalizeVipBadgeStyle, type VipBadgeStyle } from '@/utils/vipBadge'

defineOptions({ name: 'HostingWalletView' })

const { t, locale } = useI18n()
const toast = useToast()
const authStore = useAuthStore()
const configStore = useConfigStore()

interface HostingBalance {
  available: number
  frozen: number
  pendingWithdrawal: number
  totalIncome: number
  totalWithdrawn: number
}

interface HostingConfig {
  minWithdrawalAmount: number
  feeRateBalance: number
}

interface HostingLog {
  id: number
  type: string
  actionType: string | null
  amount: number
  frozen: boolean
  unfreezeAt: string | null
  relatedId: number | null
  remark: string | null
  createdAt: string
  instance: {
    id: number
    name: string
    deleted?: boolean
    buyer: {
      id: number
      username: string
      email: string | null
      avatarStyle: string
      avatarBadgeId?: string | null
    }
    host: {
      id: number
      name: string
    }
    package: {
      id: number
      name: string
    } | null
    plan: {
      id: number
      name: string
    } | null
  } | null
}

interface Withdrawal {
  id: number
  amount: number
  feeRate: number
  feeAmount: number
  actualAmount: number
  target: string
  status: string
  rejectReason: string | null
  hasProof: boolean
  failureReason?: string | null
  refundedAt?: string | null
  processedAt: string | null
  createdAt: string
}

interface HostingBlock {
  id: number
  blockedUserId: number
  username: string
  email: string | null
  avatarStyle: string
  avatarBadgeId?: string | null
  remark: string | null
  createdAt: string
}

interface HostingBlockCandidate {
  id: number
  username: string
  email: string | null
  avatarStyle: string
  avatarBadgeId?: string | null
  blocked: boolean
}

interface HostingStats {
  myHostsCount: number
  instancesOnMyHosts: number
  uniqueCustomersCount: number
  monthIncome: number
  vipLevel: number
  vipBadgeStyle?: VipBadgeStyle | null
}

type WalletTab = 'overview' | 'logs' | 'withdrawals' | 'blocks'
type LogFilter = 'all' | 'purchase' | 'renew' | 'destroy'
type MetricTone = 'default' | 'success' | 'warning' | 'info'

// 状态
const loading = ref(true)
const balance = ref<HostingBalance | null>(null)
const config = ref<HostingConfig | null>(null)
const logs = ref<HostingLog[]>([])
const withdrawals = ref<Withdrawal[]>([])
const stats = ref<HostingStats | null>(null)
const activeTab = ref<WalletTab>('overview')

// 提现表单
const showWithdrawModal = ref(false)
const withdrawForm = ref({
  amount: 10
})
const withdrawing = ref(false)

// 分页 - 收支明细
const logsPage = ref(1)
const logsTotal = ref(0)
const logsPageSize = ref(30)
const logsSearch = ref('')
const logsSearchInput = ref('')
const logsLoading = ref(false)
const logsFilter = ref<LogFilter>('all')

// 分页 - 提现记录
const withdrawalsPage = ref(1)
const withdrawalsTotal = ref(0)
const withdrawalsPageSize = ref(30)
const withdrawalsLoading = ref(false)
const withdrawalsError = ref(false)
let withdrawalSequence = 0
const blocks = ref<HostingBlock[]>([])
const blocksLoading = ref(false)
const blockSearch = ref('')
const blockCandidates = ref<HostingBlockCandidate[]>([])
const blockSearching = ref(false)
const blockActionLoading = ref<number | null>(null)

// 每页条数选项
const pageSizeOptions = [10, 30, 50, 100]

// 计算属性
const canWithdraw = computed(() => {
  if (!balance.value || !config.value) return false
  return balance.value.available >= config.value.minWithdrawalAmount
})

const logsTotalPages = computed(() => Math.ceil(logsTotal.value / logsPageSize.value))
const withdrawalsTotalPages = computed(() => Math.ceil(withdrawalsTotal.value / withdrawalsPageSize.value))

const estimatedAmount = computed(() => {
  if (!config.value) return 0
  const fee = withdrawForm.value.amount * config.value.feeRateBalance
  return withdrawForm.value.amount - fee
})

const tabs = computed((): Array<{ key: WalletTab; label: string }> => [
  { key: 'overview', label: t('hostingWallet.tabs.overview') },
  { key: 'logs', label: t('hostingWallet.tabs.logs') },
  { key: 'withdrawals', label: t('hostingWallet.tabs.withdrawals') },
  { key: 'blocks', label: t('hostingWallet.tabs.blocks') }
])

const headerStats = computed((): Array<{ key: string; label: string; value: string; tone: MetricTone }> => [
  {
    key: 'frozen',
    label: t('hostingWallet.balance.frozen'),
    value: formatMoney(balance.value?.frozen || 0),
    tone: 'warning'
  },
  {
    key: 'monthIncome',
    label: t('hostingWallet.stats.monthIncome'),
    value: formatMoney(stats.value?.monthIncome || 0),
    tone: 'success'
  },
  {
    key: 'totalIncome',
    label: t('hostingWallet.balance.totalIncome'),
    value: formatMoney(balance.value?.totalIncome || 0),
    tone: 'info'
  },
  {
    key: 'customers',
    label: t('hostingWallet.stats.uniqueCustomersCount'),
    value: String(stats.value?.uniqueCustomersCount || 0),
    tone: 'default'
  }
])

const logSummaryStats = computed((): Array<{ key: string; label: string; value: string; tone: MetricTone }> => [
  {
    key: 'available',
    label: t('hostingWallet.balance.available'),
    value: formatMoney(balance.value?.available || 0),
    tone: 'default'
  },
  {
    key: 'frozen',
    label: t('hostingWallet.balance.frozen'),
    value: formatMoney(balance.value?.frozen || 0),
    tone: 'warning'
  },
  {
    key: 'totalIncome',
    label: t('hostingWallet.balance.totalIncome'),
    value: formatMoney(balance.value?.totalIncome || 0),
    tone: 'info'
  }
])

const withdrawalSummaryStats = computed((): Array<{ key: string; label: string; value: string; tone: MetricTone }> => [
  {
    key: 'available',
    label: t('hostingWallet.balance.available'),
    value: formatMoney(balance.value?.available || 0),
    tone: 'default'
  },
  {
    key: 'monthIncome',
    label: t('hostingWallet.stats.monthIncome'),
    value: formatMoney(stats.value?.monthIncome || 0),
    tone: 'success'
  },
  {
    key: 'frozen',
    label: t('hostingWallet.balance.frozen'),
    value: formatMoney(balance.value?.frozen || 0),
    tone: 'warning'
  }
])

const hostMetaStats = computed((): Array<{ key: string; label: string; value: number }> => [
  {
    key: 'hosts',
    label: t('hostingWallet.stats.myHostsCount'),
    value: stats.value?.myHostsCount || 0
  },
  {
    key: 'instances',
    label: t('hostingWallet.stats.instancesOnMyHosts'),
    value: stats.value?.instancesOnMyHosts || 0
  }
])

const flowSteps = computed((): Array<{ key: string; title: string; desc: string }> => [
  {
    key: 'purchase',
    title: t('hostingWallet.overview.step1Title'),
    desc: t('hostingWallet.overview.step1Desc')
  },
  {
    key: 'freeze',
    title: t('hostingWallet.overview.step2Title'),
    desc: t('hostingWallet.overview.step2Desc')
  },
  {
    key: 'withdraw',
    title: t('hostingWallet.overview.step3Title'),
    desc: t('hostingWallet.overview.step3Desc')
  }
])

const overviewRules = computed((): Array<{ key: string; title: string; desc: string }> => [
  {
    key: 'minimum',
    title: t('hostingWallet.overview.minAmountTitle'),
    desc: t('hostingWallet.overview.minAmount', { amount: formatMoney(config.value?.minWithdrawalAmount || 10) })
  },
  {
    key: 'fee',
    title: t('hostingWallet.overview.feeTitle'),
    desc: t('hostingWallet.overview.feeDescNew')
  },
  {
    key: 'method',
    title: t('hostingWallet.overview.withdrawMethodTitle'),
    desc: t('hostingWallet.overview.withdrawMethodDesc')
  }
])

const logFilterOptions = computed((): Array<{ key: LogFilter; label: string }> => [
  { key: 'all', label: t('hostingWallet.logs.filterAll') },
  { key: 'purchase', label: t('hostingWallet.logs.actionTypes.purchase') },
  { key: 'renew', label: t('hostingWallet.logs.actionTypes.renew') },
  { key: 'destroy', label: t('hostingWallet.logs.actionTypes.destroy') }
])

const withdrawalHint = computed(() =>
  canWithdraw.value
    ? t('hostingWallet.modal.availableNote', { amount: formatMoney(balance.value?.available || 0) })
    : t('hostingWallet.withdraw.minAmountNote', { amount: formatMoney(config.value?.minWithdrawalAmount || 10) })
)

const hostingNotice = computed(() => configStore.hostingNotice?.trim() || '')

// logsFilter 改为后端参数，过滤通过 type 参数传给 API

// 加载数据
async function loadBalance() {
  try {
    const res = await api.hosting.getBalance()
    balance.value = res.balance
    config.value = res.config
  } catch (err) {
    console.error('Failed to load hosting balance:', err)
  }
}

async function loadStats() {
  try {
    const res = await api.hosting.getStats()
    stats.value = res.stats
  } catch (err) {
    console.error('Failed to load hosting stats:', err)
  }
}

async function loadLogs(page = 1) {
  logsLoading.value = true
  try {
    const res = await api.hosting.getLogs({ 
      page, 
      pageSize: logsPageSize.value,
      search: logsSearch.value || undefined,
      actionType: logsFilter.value !== 'all' ? logsFilter.value : undefined
    })
    logs.value = res.logs
    logsTotal.value = res.total
    logsPage.value = page
  } catch (err) {
    console.error('Failed to load hosting logs:', err)
  } finally {
    logsLoading.value = false
  }
}

async function loadWithdrawals(page = 1) {
  const sequence = ++withdrawalSequence
  withdrawalsLoading.value = true
  try {
    const res = await api.hosting.getWithdrawals({ 
      page, 
      pageSize: withdrawalsPageSize.value
    })
    if (sequence !== withdrawalSequence) return
    // The API also returns evidence. Keep only the fields needed by the user view.
    withdrawals.value = res.records.map((row: typeof res.records[number] & {
      paymentProof?: string | null; failureReason?: string | null; refundedAt?: string | null
    }) => ({
      id: row.id, amount: row.amount, actualAmount: row.actualAmount, feeRate: row.feeRate, feeAmount: row.feeAmount,
      target: row.target, status: row.status, rejectReason: row.rejectReason, processedAt: row.processedAt,
      createdAt: row.createdAt, hasProof: !!row.paymentProof, failureReason: row.failureReason, refundedAt: row.refundedAt
    }))
    withdrawalsError.value = false
    withdrawalsTotal.value = res.total
    withdrawalsPage.value = page
  } catch {
    if (sequence === withdrawalSequence) withdrawalsError.value = true
  } finally {
    if (sequence === withdrawalSequence) withdrawalsLoading.value = false
  }
}

async function loadBlocks() {
  blocksLoading.value = true
  try {
    const res = await api.hosting.getBlocks()
    blocks.value = res.blocks || []
  } catch (err) {
    console.error('Failed to load hosting blocks:', err)
  } finally {
    blocksLoading.value = false
  }
}

async function searchBlockCandidates() {
  const keyword = blockSearch.value.trim()
  if (keyword.length < 2) {
    blockCandidates.value = []
    return
  }

  blockSearching.value = true
  try {
    const res = await api.hosting.searchBlockUsers(keyword)
    blockCandidates.value = res.users || []
  } catch (err: any) {
    toast.error(err?.message || t('common.loadFailed'))
  } finally {
    blockSearching.value = false
  }
}

// 搜索
function handleLogsSearch() {
  logsSearch.value = logsSearchInput.value
  loadLogs(1)
}

// 分页
function handleLogsPageSizeChange() {
  loadLogs(1)
}

function handleWithdrawalsPageSizeChange() {
  loadWithdrawals(1)
}

function handleTabChange(tab: WalletTab) {
  activeTab.value = tab

  if (tab === 'logs') {
    loadLogs()
  } else if (tab === 'withdrawals') {
    loadWithdrawals()
  } else if (tab === 'blocks') {
    loadBlocks()
  }
}

function handleLogsFilterChange(filter: LogFilter) {
  logsFilter.value = filter
  loadLogs(1)
}

// 提现
async function submitWithdraw() {
  if (!config.value) return
  
  if (withdrawForm.value.amount < config.value.minWithdrawalAmount) {
    toast.error(t('hostingWallet.errors.minAmount', { amount: formatMoney(config.value.minWithdrawalAmount) }))
    return
  }
  
  if (balance.value && withdrawForm.value.amount > balance.value.available) {
    toast.error(t('hostingWallet.errors.exceedBalance'))
    return
  }
  
  withdrawing.value = true
  try {
    const res = await api.hosting.withdraw({
      amount: withdrawForm.value.amount
    })
    toast.success(res.message)
    showWithdrawModal.value = false
    await Promise.all([loadBalance(), loadLogs(), loadWithdrawals()])
  } catch (err: any) {
    toast.error(err?.message || t('common.error'))
  } finally {
    withdrawing.value = false
  }
}

async function blockUser(userId: number) {
  blockActionLoading.value = userId
  try {
    await api.hosting.blockUser({ userId })
    toast.success(t('hostingWallet.blocks.blockSuccess'))
    blockCandidates.value = blockCandidates.value.map(user => user.id === userId ? { ...user, blocked: true } : user)
    await loadBlocks()
  } catch (err: any) {
    toast.error(err?.message || t('common.error'))
  } finally {
    blockActionLoading.value = null
  }
}

async function unblockUser(userId: number) {
  blockActionLoading.value = userId
  try {
    await api.hosting.unblockUser(userId)
    toast.success(t('hostingWallet.blocks.unblockSuccess'))
    blocks.value = blocks.value.filter(block => block.blockedUserId !== userId)
    blockCandidates.value = blockCandidates.value.map(user => user.id === userId ? { ...user, blocked: false } : user)
  } catch (err: any) {
    toast.error(err?.message || t('common.error'))
  } finally {
    blockActionLoading.value = null
  }
}

// 格式化函数
function formatMoney(amount: number): string {
  return `¥${formatAmount(amount, locale.value)}`
}

function formatDate(dateStr: string): string {
  return new Date(dateStr).toLocaleString()
}

function formatShortDate(dateStr: string): string {
  const date = new Date(dateStr)
  return `${date.getMonth() + 1}/${date.getDate()} ${date.getHours().toString().padStart(2, '0')}:${date.getMinutes().toString().padStart(2, '0')}`
}

function getActionTypeLabel(actionType: string | null): string {
  if (!actionType) return '-'
  const key = `hostingWallet.logs.actionTypes.${actionType}`
  const label = t(key)
  return label === key ? actionType : label
}

function getActionTypeBadgeClass(actionType: string | null): string {
  const classes: Record<string, string> = {
    purchase: 'badge-success',
    renew: 'badge-info',
    destroy: 'badge-error',
    unfreeze: 'badge-warning'
  }
  return classes[actionType || ''] || 'badge-default'
}

function getMetricCardClass(tone: MetricTone): string {
  const classes: Record<MetricTone, string> = {
    default: 'border-themed bg-themed-tertiary',
    success: 'metric-success',
    warning: 'metric-warning',
    info: 'metric-info'
  }

  return classes[tone]
}

function getMetricValueClass(tone: MetricTone): string {
  const classes: Record<MetricTone, string> = {
    default: 'text-themed',
    success: 'text-[var(--success)]',
    warning: 'text-[var(--warning)]',
    info: 'text-[var(--info)]'
  }

  return classes[tone]
}

function getFlowCardClass(index: number): string {
  return ['metric-info', 'metric-warning', 'metric-success'][index] || 'border-themed bg-themed-tertiary'
}

onMounted(async () => {
  loading.value = true
  await Promise.all([loadBalance(), loadStats(), loadLogs(), loadWithdrawals(), configStore.loadPublicConfig()])
  loading.value = false
})
</script>

<template>
  <div class="kawaii-page hosting-wallet min-w-0 space-y-5 animate-fade-in">
    <div class="page-header flex-col sm:flex-row">
      <div class="min-w-0">
        <h1 class="page-title">{{ t('hostingWallet.title') }}</h1>
        <p class="page-description">{{ t('hostingWallet.description') }}</p>
      </div>
      <button
        class="btn btn-primary w-full justify-center gap-2 sm:w-auto"
        :disabled="!canWithdraw"
        @click="showWithdrawModal = true"
      >
        <svg class="h-4 w-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
          <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M17 9l-5 5-5-5m10 6H7" />
        </svg>
        {{ t('hostingWallet.withdraw.button') }}
      </button>
    </div>

    <div role="group" :aria-label="t('hostingWallet.title')" class="border-b border-themed">
      <div class="flex flex-wrap gap-1 -mb-px">
        <button
          v-for="tab in tabs"
          :key="tab.key"
          :aria-pressed="activeTab === tab.key"
          :class="[
            'wallet-tab min-h-8 border-b-2 px-3 py-1 text-sm transition-colors',
            activeTab === tab.key
              ? 'border-current font-semibold text-[var(--primary)]'
              : 'border-transparent font-medium text-themed-muted hover:text-themed'
          ]"
          @click="handleTabChange(tab.key)"
        >
          {{ tab.label }}
        </button>
      </div>
    </div>
    
    <!-- 骨架屏加载态 -->
    <div v-if="loading" class="space-y-6">
      <div class="card p-6 animate-pulse">
        <div class="flex flex-col md:flex-row md:items-center md:justify-between gap-6">
          <div class="flex-1">
            <div class="h-4 bg-themed-secondary rounded w-24 mb-3"></div>
            <div class="h-10 bg-themed-secondary rounded w-48"></div>
          </div>
          <div class="grid grid-cols-4 gap-3">
            <div v-for="i in 4" :key="i" class="h-16 bg-themed-secondary rounded-lg"></div>
          </div>
        </div>
      </div>
      <div class="card p-6 animate-pulse">
        <div class="h-6 bg-themed-secondary rounded w-32 mb-4"></div>
        <div class="space-y-3">
          <div v-for="i in 5" :key="i" class="h-12 bg-themed-secondary rounded-lg"></div>
        </div>
      </div>
    </div>
    
    <template v-else>
      <!-- 头部统计区 -->
      <div v-if="activeTab === 'overview'" class="card p-4 sm:p-6">
        <div class="flex flex-col gap-5 xl:flex-row xl:items-stretch xl:justify-between">
          <div class="min-w-0 flex-1">
            <div class="flex flex-col gap-4 sm:flex-row sm:items-start sm:justify-between">
              <div class="min-w-0 flex items-center gap-4">
                <div class="flex h-16 w-16 flex-shrink-0 items-center justify-center rounded-2xl border border-themed bg-themed-secondary p-1.5">
                  <UserAvatar
                    :username="authStore.user?.username || ''"
                    :email="authStore.user?.email"
                    :avatar-style="authStore.user?.avatarStyle || 'adventurer'"
                    :size="54"
                  />
                </div>
                <div class="min-w-0">
                  <div class="flex flex-wrap items-center gap-2">
                    <span class="badge badge-default">{{ t('hostingWallet.hostingMember') }}</span>
                    <span
                      v-if="stats && stats.vipLevel > 0"
                      class="inline-flex items-center rounded-full border px-2.5 py-1 text-xs font-medium"
                      :style="getVipBadgeInlineStyle(normalizeVipBadgeStyle(stats.vipBadgeStyle, stats.vipLevel))"
                    >
                      VIP{{ stats.vipLevel }}
                    </span>
                  </div>
                  <div class="mt-2 truncate text-lg font-semibold text-themed">{{ authStore.user?.username || '--' }}</div>
                  <div class="mt-1 flex flex-wrap items-center gap-x-3 gap-y-1 text-xs text-themed-muted sm:text-sm">
                    <span v-for="item in hostMetaStats" :key="item.key">
                      {{ item.label }} {{ item.value }}
                    </span>
                  </div>
                </div>
              </div>

              <div class="flex flex-wrap gap-2 sm:justify-end">
                <button
                  class="btn btn-primary"
                  :disabled="!canWithdraw"
                  @click="showWithdrawModal = true"
                >
                  <svg class="h-4 w-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                    <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M17 9l-5 5-5-5m10 6H7" />
                  </svg>
                  <span>{{ t('hostingWallet.withdraw.button') }}</span>
                </button>
                <button
                  class="btn btn-secondary"
                  @click="handleTabChange('withdrawals')"
                >
                  {{ t('hostingWallet.tabs.withdrawals') }}
                </button>
              </div>
            </div>

            <div class="mt-5 rounded-xl border border-themed bg-themed-secondary p-5 sm:p-6">
              <div class="text-sm font-medium text-themed-muted">
                {{ t('hostingWallet.balance.available') }}
              </div>
              <div class="mt-3 text-3xl font-semibold tracking-tight text-themed tabular-nums sm:text-4xl">
                {{ formatMoney(balance?.available || 0) }}
              </div>
              <div class="mt-4 flex flex-wrap items-center gap-2 text-sm text-themed-muted">
                <span class="inline-flex items-center rounded-full border border-themed bg-themed px-3 py-1 text-xs font-medium text-themed-secondary">
                  {{ t('hostingWallet.balance.frozenNote') }}
                </span>
                <span>{{ withdrawalHint }}</span>
              </div>
            </div>
          </div>

          <div class="grid grid-cols-1 gap-3 min-[420px]:grid-cols-2 xl:w-[22rem]">
            <div
              v-for="item in headerStats"
              :key="item.key"
              :class="['rounded-xl border p-4 sm:p-5', getMetricCardClass(item.tone)]"
            >
              <div class="flex items-center gap-2">
                <span :class="['h-1.5 w-1.5 rounded-full bg-current', getMetricValueClass(item.tone)]"></span>
                <span class="text-sm font-medium text-themed-muted">
                  {{ item.label }}
                </span>
              </div>
              <div :class="['mt-3 text-xl font-semibold tracking-tight tabular-nums sm:text-2xl', getMetricValueClass(item.tone)]">
                {{ item.value }}
              </div>
            </div>
          </div>
        </div>
      </div>

      <div v-else-if="activeTab === 'logs'" class="card rounded-xl p-4 sm:p-5 mb-4">
        <div class="flex flex-col gap-4 lg:flex-row lg:items-center lg:justify-between">
          <div class="min-w-0">
            <div class="text-sm font-semibold text-themed">{{ t('hostingWallet.tabs.logs') }}</div>
            <div class="mt-1 text-sm text-themed-muted">{{ t('hostingWallet.balance.frozenNote') }}</div>
          </div>
          <div class="grid grid-cols-1 gap-2 sm:grid-cols-3 sm:gap-3 lg:w-auto">
            <div
              v-for="item in logSummaryStats"
              :key="item.key"
              :class="['rounded-xl border p-3 sm:p-4', getMetricCardClass(item.tone)]"
            >
              <div class="flex items-center gap-1.5">
                <span :class="['h-1.5 w-1.5 rounded-full bg-current', getMetricValueClass(item.tone)]"></span>
                <span class="text-sm font-medium text-themed-muted">
                  {{ item.label }}
                </span>
              </div>
              <div :class="['mt-2 text-base font-semibold tracking-tight tabular-nums sm:text-lg', getMetricValueClass(item.tone)]">
                {{ item.value }}
              </div>
            </div>
          </div>
        </div>
      </div>

      <div v-else-if="activeTab === 'withdrawals'" class="card rounded-xl p-4 sm:p-5 mb-4">
        <div class="flex flex-col gap-4 lg:flex-row lg:items-center lg:justify-between">
          <div class="min-w-0">
            <div class="text-sm font-semibold text-themed">{{ t('hostingWallet.tabs.withdrawals') }}</div>
            <div class="mt-1 text-sm text-themed-muted">{{ withdrawalHint }}</div>
          </div>
          <div class="flex flex-col gap-3 sm:flex-row sm:items-center">
            <div class="grid grid-cols-1 gap-2 sm:grid-cols-3 sm:gap-3">
              <div
                v-for="item in withdrawalSummaryStats"
                :key="item.key"
                :class="['rounded-xl border p-3 sm:p-4', getMetricCardClass(item.tone)]"
              >
                <div class="flex items-center gap-1.5">
                  <span :class="['h-1.5 w-1.5 rounded-full bg-current', getMetricValueClass(item.tone)]"></span>
                  <span class="text-sm font-medium text-themed-muted">
                    {{ item.label }}
                  </span>
                </div>
                <div :class="['mt-2 text-base font-semibold tracking-tight tabular-nums sm:text-lg', getMetricValueClass(item.tone)]">
                  {{ item.value }}
                </div>
              </div>
            </div>
          </div>
        </div>
      </div>

      <div v-else-if="activeTab === 'blocks'" class="card rounded-xl p-4 sm:p-5 mb-4">
        <div class="flex flex-col gap-2 lg:flex-row lg:items-center lg:justify-between">
          <div>
            <div class="text-sm font-semibold text-themed">{{ t('hostingWallet.blocks.title') }}</div>
            <div class="mt-1 text-sm text-themed-muted">{{ t('hostingWallet.blocks.description') }}</div>
          </div>
          <div class="rounded-xl border border-themed bg-themed-tertiary px-4 py-3 text-sm text-themed-secondary">
            {{ t('hostingWallet.blocks.total', { count: blocks.length }) }}
          </div>
        </div>
      </div>

      <!-- 概览内容 -->
      <div v-if="activeTab === 'overview'" class="grid gap-4 xl:grid-cols-[minmax(0,1.45fr)_minmax(19rem,0.95fr)]">
        <div class="card rounded-xl p-5 sm:p-6">
          <div class="flex flex-col gap-2 sm:flex-row sm:items-center sm:justify-between">
            <div>
              <h3 class="text-base font-semibold text-themed">{{ t('hostingWallet.overview.howItWorks') }}</h3>
              <p class="mt-1 text-sm text-themed-muted">{{ t('hostingWallet.description') }}</p>
            </div>
            <span class="inline-flex w-fit items-center rounded-full border border-themed bg-themed-secondary px-3 py-1 text-xs font-medium text-themed-secondary">
              {{ t('hostingWallet.balance.frozenNote') }}
            </span>
          </div>

          <div class="mt-5 grid gap-3 md:grid-cols-3">
            <div
              v-for="(step, index) in flowSteps"
              :key="step.key"
              :class="['rounded-xl border p-4 sm:p-5', getFlowCardClass(index)]"
            >
              <div class="flex items-start gap-3">
                <div class="flow-index flex h-8 w-8 shrink-0 items-center justify-center rounded-md text-sm font-semibold">
                  {{ index + 1 }}
                </div>
                <div class="min-w-0">
                  <div class="text-sm font-semibold text-themed">{{ step.title }}</div>
                  <div class="mt-1 text-sm leading-6 text-themed-muted">{{ step.desc }}</div>
                </div>
              </div>
            </div>
          </div>

          <div
            v-if="hostingNotice"
            class="mt-5 rounded-xl border border-themed bg-themed-secondary p-4 sm:p-5"
          >
            <div class="flex items-center gap-2">
              <div class="flex h-8 w-8 flex-shrink-0 items-center justify-center rounded-lg bg-primary-500/10 text-[var(--primary)]">
                <svg class="h-4 w-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                  <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M13 16h-1v-4h-1m1-4h.01M12 22C6.477 22 2 17.523 2 12S6.477 2 12 2s10 4.477 10 10-4.477 10-10 10z" />
                </svg>
              </div>
              <div class="text-sm font-semibold text-themed">{{ t('hostingWallet.notice.title') }}</div>
            </div>

            <div class="mt-3 rounded-lg border border-themed bg-themed p-4 sm:p-5">
              <div class="whitespace-pre-line break-words text-sm leading-7 text-themed-secondary">
                {{ hostingNotice }}
              </div>
            </div>
          </div>
        </div>

        <div class="space-y-4">
          <div class="card rounded-xl p-5 sm:p-6">
            <h3 class="text-base font-semibold text-themed">{{ t('hostingWallet.overview.title') }}</h3>
            <div class="mt-4 divide-y divide-themed">
              <div
                v-for="rule in overviewRules"
                :key="rule.key"
                class="py-4 first:pt-0 last:pb-0"
              >
                <div class="text-sm font-medium text-themed">{{ rule.title }}</div>
                <div class="mt-1 text-sm leading-6 text-themed-muted">{{ rule.desc }}</div>
              </div>
            </div>
          </div>

          <div :class="['rounded-xl border p-5 sm:p-6', canWithdraw ? 'metric-success' : 'border-themed bg-themed-secondary']">
            <div class="flex flex-wrap items-center justify-between gap-4">
              <div class="min-w-0">
                <div class="text-sm font-semibold text-themed">{{ t('hostingWallet.withdraw.button') }}</div>
                <div class="mt-1 text-sm leading-6 text-themed-muted">{{ withdrawalHint }}</div>
              </div>
              <button
                class="btn btn-primary"
                :disabled="!canWithdraw"
                @click="showWithdrawModal = true"
              >
                <svg class="h-4 w-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                  <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M17 9l-5 5-5-5m10 6H7" />
                </svg>
                <span>{{ t('hostingWallet.withdraw.button') }}</span>
              </button>
            </div>
          </div>
        </div>
      </div>
      
      <!-- 收支明细 -->
      <div v-if="activeTab === 'logs'" class="card rounded-xl">
        <!-- 搜索和筛选 -->
        <div class="border-b border-themed p-4 sm:p-5">
          <div class="flex flex-col gap-3 xl:flex-row xl:items-center xl:justify-between">
            <div class="flex w-full min-w-0 items-center gap-2 xl:max-w-xl">
              <div class="relative min-w-0 flex-1">
                <svg class="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-themed-muted" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                  <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M21 21l-4.35-4.35m1.85-5.15a7 7 0 11-14 0 7 7 0 0114 0z" />
                </svg>
                <input
                  v-model="logsSearchInput"
                  :aria-label="t('hostingWallet.logs.searchPlaceholder')"
                  type="text"
                  :placeholder="t('hostingWallet.logs.searchPlaceholder')"
                  class="input pl-9"
                  @keyup.enter="handleLogsSearch"
                />
              </div>
              <button
                class="btn btn-secondary shrink-0"
                @click="handleLogsSearch"
              >
                {{ t('common.search') }}
              </button>
            </div>

            <div class="flex flex-col gap-3 lg:flex-row lg:items-center xl:justify-end">
              <div class="w-full lg:w-auto">
                <div class="flex w-full min-w-0 flex-wrap gap-1 rounded-md bg-themed-secondary p-1">
                  <button
                    v-for="filter in logFilterOptions"
                    :key="filter.key"
                    class="btn btn-sm min-w-0 grow lg:grow-0"
                    :aria-pressed="logsFilter === filter.key"
                    :class="logsFilter === filter.key
                      ? 'bg-themed text-themed shadow-sm border border-themed'
                      : 'text-themed-muted hover:bg-themed-hover hover:text-themed'"
                    @click="handleLogsFilterChange(filter.key)"
                  >
                    {{ filter.label }}
                  </button>
                </div>
              </div>

              <select
                v-model="logsPageSize"
                :aria-label="t('hostingWallet.perPage')"
                class="input w-full lg:w-auto"
                @change="handleLogsPageSizeChange"
              >
                <option v-for="size in pageSizeOptions" :key="size" :value="size">{{ size }} {{ t('hostingWallet.perPage') }}</option>
              </select>
            </div>
          </div>
        </div>
        
        <!-- 骨架屏加载态 -->
        <div v-if="logsLoading" class="p-4 space-y-3">
          <div v-for="i in 5" :key="i" class="animate-pulse">
            <div class="flex items-center gap-4 p-4 bg-themed-secondary rounded-xl border border-themed">
              <div class="w-10 h-10 bg-themed-tertiary rounded-full"></div>
              <div class="flex-1 space-y-2">
                <div class="h-4 bg-themed-tertiary rounded w-3/4"></div>
                <div class="h-3 bg-themed-tertiary rounded w-1/2"></div>
              </div>
              <div class="h-6 bg-themed-tertiary rounded w-20"></div>
            </div>
          </div>
        </div>
        
        <!-- 空状态 -->
        <div v-else-if="logs.length === 0" class="p-12 text-center">
          <div class="w-16 h-16 mx-auto mb-4 rounded-full bg-themed-secondary flex items-center justify-center">
            <svg class="w-8 h-8 text-themed-muted" fill="none" stroke="currentColor" viewBox="0 0 24 24">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M9 5H7a2 2 0 00-2 2v12a2 2 0 002 2h10a2 2 0 002-2V7a2 2 0 00-2-2h-2M9 5a2 2 0 002 2h2a2 2 0 002-2M9 5a2 2 0 012-2h2a2 2 0 012 2" />
            </svg>
          </div>
          <div class="text-base font-medium text-themed">{{ logsSearch ? t('common.noSearchResults') : t('hostingWallet.logs.noRecords') }}</div>
          <div class="text-sm text-themed-muted mt-1">{{ t('hostingWallet.logs.emptyHint') }}</div>
        </div>
        
        <template v-else>
          <!-- PC端表格 -->
          <div class="hidden overflow-hidden lg:block">
            <table class="w-full table-fixed">
              <thead class="bg-themed-secondary">
                <tr>
                  <th class="w-[13%] px-4 py-3 text-left text-xs font-medium text-themed-muted">{{ t('hostingWallet.logs.columns.type') }}</th>
                  <th class="w-[14%] px-4 py-3 text-left text-xs font-medium text-themed-muted">{{ t('hostingWallet.logs.columns.amount') }}</th>
                  <th class="w-[14%] px-4 py-3 text-left text-xs font-medium text-themed-muted">{{ t('hostingWallet.logs.columns.status') }}</th>
                  <th class="w-[18%] px-4 py-3 text-left text-xs font-medium text-themed-muted">{{ t('hostingWallet.logs.columns.buyer') }}</th>
                  <th class="w-[25%] px-4 py-3 text-left text-xs font-medium text-themed-muted">{{ t('hostingWallet.logs.columns.instance') }}</th>
                  <th class="w-[16%] px-4 py-3 text-left text-xs font-medium text-themed-muted">{{ t('hostingWallet.logs.columns.time') }}</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-themed">
                <tr v-for="log in logs" :key="log.id" :class="['hover:bg-themed-secondary transition-colors', { 'opacity-60': log.instance?.deleted }]">
                  <td class="px-4 py-3">
                    <span :class="['badge', getActionTypeBadgeClass(log.actionType)]">
                      {{ getActionTypeLabel(log.actionType) }}
                    </span>
                  </td>
                  <td class="px-4 py-3">
                    <span :class="['font-mono font-semibold', log.amount >= 0 ? 'text-[var(--success)]' : 'text-[var(--destructive)]']">
                      {{ log.amount >= 0 ? '+' : '' }}{{ formatMoney(log.amount) }}
                    </span>
                  </td>
                  <td class="px-4 py-3">
                    <span v-if="log.frozen" class="inline-flex items-center gap-1.5 text-[var(--warning)] text-sm">
                      <span class="w-2 h-2 shrink-0 bg-current rounded-full"></span>
                      {{ t('hostingWallet.logs.status.frozen') }}
                    </span>
                    <span v-else class="inline-flex items-center gap-1.5 text-[var(--success)] text-sm">
                      <span class="w-2 h-2 shrink-0 bg-current rounded-full"></span>
                      {{ t('hostingWallet.logs.status.unfrozen') }}
                    </span>
                  </td>
                  <td class="px-4 py-3">
                    <div v-if="log.instance" class="flex items-center gap-2">
                      <UserAvatar :username="log.instance.buyer.username" :avatar-style="log.instance.buyer.avatarStyle" :badge-id="log.instance.buyer.avatarBadgeId || null" :size="28" class="shrink-0" />
                      <span class="truncate text-sm text-themed">{{ log.instance.buyer.username || t('hostingWallet.logs.unknownUser') }}</span>
                    </div>
                    <span v-else class="text-themed-muted">-</span>
                  </td>
                  <td class="px-4 py-3">
                    <template v-if="log.instance">
                      <div class="truncate text-sm text-themed">
                        <RouterLink
                          :to="{ name: 'instance-detail', params: { id: log.instance.id } }"
                          class="link-primary font-mono"
                        >
                          {{ log.instance.id }}
                        </RouterLink>
                        <span class="mx-1">{{ log.instance.name }}</span>
                        <span v-if="log.instance.deleted" class="text-xs text-themed-muted">({{ t('common.deleted') }})</span>
                      </div>
                      <div class="truncate text-xs text-themed-muted">
                        <RouterLink
                          :to="{ name: 'my-host-detail', params: { id: log.instance.host.id } }"
                          class="hover:text-[var(--primary)] hover:underline"
                        >
                          {{ log.instance.host.name }}
                        </RouterLink>
                      </div>
                    </template>
                    <span v-else class="text-sm text-themed-muted">-</span>
                  </td>
                  <td class="px-4 py-3 text-sm text-themed-muted">{{ formatShortDate(log.createdAt) }}</td>
                </tr>
              </tbody>
            </table>
          </div>
          
          <!-- 移动端卡片 -->
          <div class="p-4 space-y-2 lg:hidden">
            <div
              v-for="log in logs"
              :key="log.id"
              :class="['rounded-lg border border-themed', { 'opacity-60': log.instance?.deleted }]"
            >
              <!-- 无实例信息的紧凑卡片（提现、扣余额等） -->
              <div v-if="!log.instance" class="flex items-center justify-between gap-2 px-4 py-3">
                <div class="flex items-center gap-2">
                  <span :class="['badge', getActionTypeBadgeClass(log.actionType)]">
                    {{ getActionTypeLabel(log.actionType) }}
                  </span>
                  <span :class="['font-mono font-semibold text-sm', log.amount >= 0 ? 'text-[var(--success)]' : 'text-[var(--destructive)]']">
                    {{ log.amount >= 0 ? '+' : '' }}{{ formatMoney(log.amount) }}
                  </span>
                </div>
                <span class="text-xs text-themed-muted whitespace-nowrap">{{ formatShortDate(log.createdAt) }}</span>
              </div>

              <!-- 有实例信息的详细卡片 -->
              <template v-else>
                <div class="px-4 pt-3 pb-2">
                  <!-- 第一行：类型 + 金额 -->
                  <div class="flex items-center justify-between gap-2 mb-2">
                    <span :class="['badge', getActionTypeBadgeClass(log.actionType)]">
                      {{ getActionTypeLabel(log.actionType) }}
                    </span>
                    <span :class="['font-mono font-semibold text-sm', log.amount >= 0 ? 'text-[var(--success)]' : 'text-[var(--destructive)]']">
                      {{ log.amount >= 0 ? '+' : '' }}{{ formatMoney(log.amount) }}
                    </span>
                  </div>
                  <!-- 第二行：购买者 -->
                  <div class="flex items-center gap-2">
                    <UserAvatar :username="log.instance.buyer.username" :avatar-style="log.instance.buyer.avatarStyle" :badge-id="log.instance.buyer.avatarBadgeId || null" :size="20" class="shrink-0" />
                    <span class="text-sm text-themed truncate">{{ log.instance.buyer.username }}</span>
                  </div>
                </div>
                <!-- 底栏：实例信息 + 时间 -->
                <div class="flex items-center justify-between gap-2 px-4 py-2 border-t border-themed text-xs text-themed-muted">
                  <span class="truncate">
                    <RouterLink
                      :to="{ name: 'instance-detail', params: { id: log.instance.id } }"
                      class="link-primary font-mono"
                    >{{ log.instance.id }}</RouterLink>
                    <span class="mx-0.5">{{ log.instance.name }}</span>
                    <span v-if="log.instance.deleted" class="text-themed-muted">({{ t('common.deleted') }})</span>
                    <span class="mx-0.5">·</span>
                    <RouterLink
                      :to="{ name: 'my-host-detail', params: { id: log.instance.host.id } }"
                      class="hover:text-[var(--primary)] hover:underline"
                    >{{ log.instance.host.name }}</RouterLink>
                  </span>
                  <span class="whitespace-nowrap">{{ formatShortDate(log.createdAt) }}</span>
                </div>
              </template>
            </div>
          </div>
        </template>
        
        <!-- 分页 -->
        <div v-if="logsTotalPages > 1" class="grid grid-cols-1 gap-3 p-4 border-t border-themed sm:grid-cols-[auto_1fr] sm:items-center">
          <span class="text-sm text-themed-muted">{{ t('common.total') }} {{ logsTotal }} {{ t('common.items') }}</span>
          <div class="grid grid-cols-[1fr_auto_1fr] items-center gap-2 sm:flex sm:justify-end">
            <button
              :disabled="logsPage === 1"
              class="btn btn-sm btn-ghost justify-self-start"
              @click="loadLogs(logsPage - 1)"
            >
              {{ t('hostingWallet.prevPage') }}
            </button>
            <span class="justify-self-center text-sm text-themed-muted px-2">{{ logsPage }} / {{ logsTotalPages }}</span>
            <button
              :disabled="logsPage >= logsTotalPages"
              class="btn btn-sm btn-ghost justify-self-end"
              @click="loadLogs(logsPage + 1)"
            >
              {{ t('hostingWallet.nextPage') }}
            </button>
          </div>
        </div>
      </div>
      
      <!-- 提现记录 -->
      <div v-if="activeTab === 'withdrawals'" class="card rounded-xl">
        <!-- 分页控制 -->
        <div class="border-b border-themed p-4 sm:p-5">
          <div class="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
            <div>
              <div class="text-sm font-medium text-themed">{{ t('hostingWallet.tabs.withdrawals') }}</div>
              <div class="mt-1 text-sm text-themed-muted">{{ t('common.total') }} {{ withdrawalsTotal }} {{ t('common.items') }}</div>
            </div>
            <div class="flex flex-col gap-2 sm:flex-row sm:items-center">
              <select
                v-model="withdrawalsPageSize"
                :aria-label="t('hostingWallet.perPage')"
                class="input w-full sm:w-auto"
                @change="handleWithdrawalsPageSizeChange"
              >
                <option v-for="size in pageSizeOptions" :key="size" :value="size">{{ size }} {{ t('hostingWallet.perPage') }}</option>
              </select>
            </div>
          </div>
        </div>
        
        <!-- 骨架屏加载态 -->
        <div v-if="withdrawalsLoading" class="p-4 space-y-3">
          <div v-for="i in 3" :key="i" class="animate-pulse">
            <div class="flex items-center gap-4 p-4 bg-themed-secondary rounded-xl border border-themed">
              <div class="flex-1 space-y-2">
                <div class="h-4 bg-themed-tertiary rounded w-1/2"></div>
                <div class="h-3 bg-themed-tertiary rounded w-1/3"></div>
              </div>
              <div class="h-6 bg-themed-tertiary rounded w-16"></div>
            </div>
          </div>
        </div>
        
        <!-- 空状态 -->
        <div v-else-if="withdrawalsError" role="alert" class="space-y-2 p-4 text-sm">
          <p>{{ t('billingUX.withdrawalsFailed') }}</p>
          <button class="btn btn-secondary" @click="loadWithdrawals(withdrawalsPage)">{{ t('common.retry') }}</button>
        </div>
        <div v-else-if="withdrawals.length === 0" class="p-12 text-center">
          <div class="w-16 h-16 mx-auto mb-4 rounded-full bg-themed-secondary flex items-center justify-center">
            <svg class="w-8 h-8 text-themed-muted" fill="none" viewBox="0 0 24 24" stroke="currentColor">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M20 12V8H6a2 2 0 01-2-2c0-1.1.9-2 2-2h12v4M4 6v12a2 2 0 002 2h14v-4M18 12a2 2 0 100 4 2 2 0 000-4z" />
            </svg>
          </div>
          <div class="text-base font-medium text-themed">{{ t('hostingWallet.withdrawals.emptyTitle') }}</div>
          <div class="text-sm text-themed-muted mt-1">{{ t('hostingWallet.withdrawals.emptyHint') }}</div>
          <button
            v-if="canWithdraw"
            class="btn btn-primary mt-4"
            @click="showWithdrawModal = true"
          >
            <svg class="h-4 w-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M17 9l-5 5-5-5m10 6H7" />
            </svg>
            <span>{{ t('hostingWallet.withdrawals.startEarning') }}</span>
          </button>
        </div>
        
        <template v-else>
          <!-- PC端表格 -->
          <div class="hidden overflow-hidden lg:block">
            <table class="w-full table-fixed">
              <thead class="bg-themed-secondary">
                <tr>
                  <th class="w-[18%] px-4 py-3 text-left text-xs font-medium text-themed-muted">{{ t('hostingWallet.withdrawals.columns.amount') }}</th>
                  <th class="w-[18%] px-4 py-3 text-left text-xs font-medium text-themed-muted">{{ t('billingUX.payout') }}</th>
                  <th class="w-[18%] px-4 py-3 text-left text-xs font-medium text-themed-muted">{{ t('hostingWallet.withdrawals.columns.target') }}</th>
                  <th class="w-[28%] px-4 py-3 text-left text-xs font-medium text-themed-muted">{{ t('hostingWallet.withdrawals.columns.status') }}</th>
                  <th class="w-[18%] px-4 py-3 text-left text-xs font-medium text-themed-muted">{{ t('hostingWallet.withdrawals.columns.time') }}</th>
                </tr>
              </thead>
              <tbody class="divide-y divide-themed">
                <tr v-for="w in withdrawals" :key="w.id" class="hover:bg-themed-secondary transition-colors [overflow-wrap:anywhere]">
                  <td class="px-4 py-3 font-mono text-sm text-themed tabular-nums">{{ formatMoney(w.amount) }}</td>
                  <td class="px-4 py-3 font-mono text-sm font-semibold text-themed tabular-nums">{{ formatMoney(w.actualAmount) }}</td>
                  <td class="px-4 py-3 text-sm text-themed">{{ w.target === 'balance' ? t('hostingWallet.withdrawals.target.balance') : w.target.toUpperCase() }}</td>
                  <td class="px-4 py-3">
                    <WithdrawalProgress :row="w" :has-proof="w.hasProof">
                      <template #help><RouterLink class="underline" :to="ticketsPath()">{{ t('nav.tickets') }}</RouterLink></template>
                    </WithdrawalProgress>
                  </td>
                  <td class="px-4 py-3 text-sm text-themed-muted">{{ formatDate(w.createdAt) }}</td>
                </tr>
              </tbody>
            </table>
          </div>
          
          <!-- 移动端卡片 -->
          <div class="p-4 space-y-3 lg:hidden">
            <div v-for="w in withdrawals" :key="w.id" class="space-y-2 p-4 bg-themed-secondary rounded-xl border border-themed [overflow-wrap:anywhere]">
              <div class="flex flex-wrap items-center justify-between gap-2 mb-2">
                <span class="font-mono font-semibold text-lg text-themed">{{ formatMoney(w.amount) }}</span>
                <span>{{ w.target === 'balance' ? t('hostingWallet.withdrawals.target.balance') : w.target.toUpperCase() }}</span>
              </div>
              <WithdrawalProgress :row="w" :has-proof="w.hasProof">
                <template #help><RouterLink class="underline" :to="ticketsPath()">{{ t('nav.tickets') }}</RouterLink></template>
              </WithdrawalProgress>
              <div class="flex flex-wrap items-center justify-between gap-2 text-sm">
                <span class="text-themed-muted">{{ t('billingUX.payout') }}</span>
                <span class="font-mono font-semibold text-themed tabular-nums">{{ formatMoney(w.actualAmount) }}</span>
              </div>
              <div class="flex flex-wrap items-center justify-between gap-2 text-sm mt-1">
                <span class="text-themed-muted">{{ t('hostingWallet.withdrawals.columns.time') }}</span>
                <span class="text-themed">{{ formatShortDate(w.createdAt) }}</span>
              </div>
            </div>
          </div>
        </template>
        
        <!-- 分页 -->
        <div v-if="withdrawalsTotalPages > 1" class="p-4 border-t border-themed">
          <div class="grid grid-cols-[1fr_auto_1fr] items-center gap-2 sm:flex sm:justify-center">
            <button
              :disabled="withdrawalsPage === 1"
              class="btn btn-sm btn-ghost justify-self-start"
              @click="loadWithdrawals(withdrawalsPage - 1)"
            >
              {{ t('hostingWallet.prevPage') }}
            </button>
            <span class="justify-self-center text-sm text-themed-muted px-2">{{ withdrawalsPage }} / {{ withdrawalsTotalPages }}</span>
            <button
              :disabled="withdrawalsPage >= withdrawalsTotalPages"
              class="btn btn-sm btn-ghost justify-self-end"
              @click="loadWithdrawals(withdrawalsPage + 1)"
            >
              {{ t('hostingWallet.nextPage') }}
            </button>
          </div>
        </div>
      </div>

      <!-- 黑名单 -->
      <div v-if="activeTab === 'blocks'" class="space-y-4">
        <div class="card rounded-xl p-4 sm:p-5">
          <div class="flex flex-col gap-3 lg:flex-row lg:items-end">
            <div class="flex-1">
              <label for="hosting-wallet-block-search" class="mb-2 block text-sm font-medium text-themed">{{ t('hostingWallet.blocks.searchLabel') }}</label>
              <input id="hosting-wallet-block-search"
                v-model="blockSearch"
                type="text"
                class="input"
                :placeholder="t('hostingWallet.blocks.searchPlaceholder')"
                @keyup.enter="searchBlockCandidates"
              />
            </div>
            <button
              class="btn btn-primary"
              :disabled="blockSearching"
              @click="searchBlockCandidates"
            >
              {{ blockSearching ? t('common.loading') : t('common.search') }}
            </button>
          </div>

          <div v-if="blockCandidates.length > 0" class="mt-4 divide-y divide-themed rounded-xl border border-themed">
            <div
              v-for="candidate in blockCandidates"
              :key="candidate.id"
              class="flex flex-col gap-3 p-4 sm:flex-row sm:items-center sm:justify-between"
            >
              <div class="flex min-w-0 items-center gap-3">
                <UserAvatar
                  :username="candidate.username"
                  :email="candidate.email"
                  :avatar-style="candidate.avatarStyle"
                  :badge-id="candidate.avatarBadgeId || null"
                  :size="36"
                />
                <div class="min-w-0">
                  <div class="truncate text-sm font-medium text-themed">{{ candidate.username }}</div>
                  <div class="truncate text-xs text-themed-muted">UID {{ candidate.id }} · {{ candidate.email || t('common.notSet') }}</div>
                </div>
              </div>
              <button
                v-if="candidate.blocked"
                class="btn btn-secondary btn-sm"
                :disabled="blockActionLoading === candidate.id"
                @click="unblockUser(candidate.id)"
              >
                {{ t('hostingWallet.blocks.unblock') }}
              </button>
              <button
                v-else
                class="btn btn-danger btn-sm"
                :disabled="blockActionLoading === candidate.id"
                @click="blockUser(candidate.id)"
              >
                {{ t('hostingWallet.blocks.block') }}
              </button>
            </div>
          </div>
          <div v-else-if="blockSearch.trim().length >= 2 && !blockSearching" class="mt-4 rounded-xl border border-themed p-4 text-sm text-themed-muted">
            {{ t('hostingWallet.blocks.noSearchResults') }}
          </div>
        </div>

        <div class="card rounded-xl">
          <div class="border-b border-themed p-4 sm:p-5">
            <div class="text-sm font-medium text-themed">{{ t('hostingWallet.blocks.blockedUsers') }}</div>
            <div class="mt-1 text-sm text-themed-muted">{{ t('hostingWallet.blocks.effectHint') }}</div>
          </div>

          <div v-if="blocksLoading" class="p-8 text-center text-themed-muted">
            {{ t('common.loading') }}
          </div>
          <div v-else-if="blocks.length === 0" class="p-12 text-center">
            <div class="text-base font-medium text-themed">{{ t('hostingWallet.blocks.emptyTitle') }}</div>
            <div class="mt-1 text-sm text-themed-muted">{{ t('hostingWallet.blocks.emptyHint') }}</div>
          </div>
          <div v-else class="divide-y divide-themed">
            <div
              v-for="block in blocks"
              :key="block.id"
              class="flex flex-col gap-3 p-4 sm:flex-row sm:items-center sm:justify-between"
            >
              <div class="flex min-w-0 items-center gap-3">
                <UserAvatar
                  :username="block.username"
                  :email="block.email"
                  :avatar-style="block.avatarStyle"
                  :badge-id="block.avatarBadgeId || null"
                  :size="38"
                />
                <div class="min-w-0">
                  <div class="truncate text-sm font-medium text-themed">{{ block.username }}</div>
                  <div class="truncate text-xs text-themed-muted">
                    UID {{ block.blockedUserId }} · {{ block.email || t('common.notSet') }} · {{ formatShortDate(block.createdAt) }}
                  </div>
                </div>
              </div>
              <button
                class="btn btn-secondary btn-sm"
                :disabled="blockActionLoading === block.blockedUserId"
                @click="unblockUser(block.blockedUserId)"
              >
                {{ t('hostingWallet.blocks.unblock') }}
              </button>
            </div>
          </div>
        </div>
      </div>
    </template>
    
    <!-- 提现弹窗 -->
    <Teleport to="body">
      <div v-if="showWithdrawModal" class="modal-overlay">
        <div class="modal-backdrop" @click="showWithdrawModal = false"></div>
        <div v-dialog-focus @keydown.esc.stop="showWithdrawModal = false" :aria-busy="withdrawing" class="modal-content max-w-md">
          <div class="modal-header">
            <h3 class="modal-title">{{ t('hostingWallet.modal.title') }}</h3>
            <button class="btn btn-ghost btn-sm" :aria-label="$t('common.close')" @click="showWithdrawModal = false">
              <svg aria-hidden="true" class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12" />
              </svg>
            </button>
          </div>
          
          <div class="modal-body space-y-4">
            <div>
              <label for="hosting-withdraw-amount" class="mb-2 block text-sm font-medium">{{ t('hostingWallet.modal.amount') }}</label>
              <div class="relative">
                <span class="absolute left-3 top-1/2 -translate-y-1/2 text-themed-muted font-medium">¥</span>
                <input
                  id="hosting-withdraw-amount"
                  v-model.number="withdrawForm.amount"
                  type="number"
                  :min="config?.minWithdrawalAmount || 10"
                  :max="balance?.available || 0"
                  class="input w-full pl-7 font-mono"
                />
              </div>
              <div class="text-xs text-themed-muted mt-2">{{ t('hostingWallet.modal.availableNote', { amount: formatMoney(balance?.available || 0) }) }}</div>
            </div>

            <div class="p-4 rounded-xl border border-themed bg-themed-secondary">
              <div class="flex items-center gap-2">
                <span class="flex h-7 w-7 flex-shrink-0 items-center justify-center rounded-lg bg-primary-500/10 text-[var(--primary)]">
                  <svg class="w-4 h-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                    <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M3 10h18M7 15h1m4 0h1m-7 4h12a3 3 0 003-3V8a3 3 0 00-3-3H6a3 3 0 00-3 3v8a3 3 0 003 3z" />
                  </svg>
                </span>
                <span class="text-sm font-medium text-themed">{{ t('hostingWallet.modal.targetBalance', { rate: ((config?.feeRateBalance || 0.05) * 100).toFixed(0) }) }}</span>
              </div>
              <div class="text-xs text-themed-muted mt-2">
                {{ t('hostingWallet.modal.manualWithdrawNote') }}
              </div>
            </div>

            <div class="bg-themed-secondary rounded-xl border border-themed p-4 space-y-2">
              <div class="flex flex-wrap justify-between gap-2 text-sm">
                <span class="text-themed-muted">{{ t('hostingWallet.modal.summary.amount') }}</span>
                <span class="font-mono text-themed">{{ formatMoney(withdrawForm.amount) }}</span>
              </div>
              <div class="flex flex-wrap justify-between gap-2 text-sm">
                <span class="text-themed-muted">{{ t('hostingWallet.modal.summary.fee') }}</span>
                <span class="font-mono text-[var(--destructive)]">-{{ formatMoney(withdrawForm.amount - estimatedAmount) }}</span>
              </div>
              <div class="flex flex-wrap justify-between gap-2 text-base pt-2 border-t border-themed">
                <span class="font-medium text-themed">{{ t('hostingWallet.modal.summary.actual') }}</span>
                <span class="font-mono font-bold text-[var(--success)]">{{ formatMoney(estimatedAmount) }}</span>
              </div>
            </div>
          </div>
          
          <div class="modal-footer">
            <button class="btn btn-ghost" @click="showWithdrawModal = false">
              {{ t('hostingWallet.modal.cancel') }}
            </button>
            <button
              :disabled="withdrawing"
              class="btn btn-primary"
              @click="submitWithdraw"
            >
              <span v-if="withdrawing" class="loading loading-spinner loading-sm mr-2"></span>
              {{ withdrawing ? t('hostingWallet.modal.submitting') : t('hostingWallet.modal.confirm') }}
            </button>
          </div>
        </div>
      </div>
    </Teleport>
  </div>
</template>

<style scoped>
.hosting-wallet,
.modal-body {
  overflow-wrap: anywhere;
}

.badge-info {
  color: var(--info);
  background: color-mix(in srgb, currentColor 10%, transparent);
}

.metric-success { --metric: var(--success); }
.metric-warning { --metric: var(--warning); }
.metric-info { --metric: var(--info); }

:is(.metric-success, .metric-warning, .metric-info) {
  border-color: color-mix(in srgb, var(--metric) 18%, var(--border));
  background: color-mix(in srgb, var(--metric) 5%, var(--card));
}

.flow-index {
  background: color-mix(in srgb, var(--metric, var(--primary)) 10%, transparent);
  color: var(--metric, var(--primary));
}

.hosting-wallet table :is(th, td) {
  padding: 0.5rem;
  overflow-wrap: anywhere;
}

.hosting-wallet table .badge {
  max-width: 100%;
  white-space: normal;
}

@media (pointer: coarse), (max-width: 767px) {
  .wallet-tab {
    min-height: var(--tap-target);
  }
}
</style>
