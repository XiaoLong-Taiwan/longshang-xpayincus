<script setup lang="ts">
import { ref, computed, watch, onMounted, onUnmounted, onActivated, onDeactivated } from 'vue'
import { useInstanceHistory } from '@/composables/useInstanceHistory'
import { helpPath, walletPath, marketPath, terminalPath } from '@/utils/app-paths'
import type { RenewalForecast } from '@/api'
import { RouterLink } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { useAuthStore } from '@/stores/auth'
import { useConfigStore } from '@/stores/config'
import { useThemeStore } from '@/stores/theme'
import api, { type VipLevelProgress, type VipProgressCondition, type VipProgressMetric } from '@/api'
import Skeleton from '@/components/Skeleton.vue'
import { formatMemory, formatDisk, getStatusInfo } from '@/utils/formatters'
import type { Instance, UserBalance } from '@/types/api'
import DistroIcon from '@/components/icons/DistroIcon.vue'
import FlagIcon from '@/components/FlagIcon.vue'
import InstanceDisplayIcon from '@/components/InstanceDisplayIcon.vue'
import { Activity, ArrowRight, Coins, Pin, PinOff, Server, SquareTerminal, Wallet } from 'lucide-vue-next'
import DashboardStat from '@/components/layout/DashboardStat.vue'
import { freeSiteCopy } from '@/utils/freeSiteFun'
import { getVipBadgeInlineStyle, normalizeVipBadgeStyle, type VipBadgeStyle } from '@/utils/vipBadge'
import { instanceCreatePath, instanceDetailPath, instancesPath } from '@/utils/app-paths'

// 为 KeepAlive include 匹配定义组件名称（必须在所有 import 之后）
defineOptions({ name: 'DashboardView' })

// 遮蔽 IPv4 地址后两位，例如：1.2.3.4 -> 1.2.*.*
function maskIpv4(ip: string | null | undefined): string | null {
  if (!ip) return null
  const parts = ip.split('.')
  if (parts.length === 4) {
    return `${parts[0]}.${parts[1]}.*.*`
  }
  return ip
}

function isIpv4Address(ip: string | null | undefined): boolean {
  if (!ip) return false
  return /^(?:(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)\.){3}(?:25[0-5]|2[0-4][0-9]|[01]?[0-9][0-9]?)$/.test(ip)
}

// 获取显示的IP地址：有NAT的模式显示NAT公网IP，纯IPv6模式显示IPv6，其他显示内网IPv4
function getDisplayIp(instance: Instance): string | null {
  const networkMode = instance.networkMode || instance.network_mode
  // 有 NAT 端口映射的模式：显示 NAT 公网 IP
  const hasNat = networkMode === 'nat' || networkMode === 'nat_ipv6' || networkMode === 'nat_ipv6_nat'
  if (hasNat) {
    const natPublicIp = instance.natPublicIp || instance.host?.nat_public_ip
    if (isIpv4Address(natPublicIp)) {
      return maskIpv4(natPublicIp)
    }
    if (networkMode === 'nat_ipv6' && instance.ipv6) {
      return instance.ipv6
    }
    return maskIpv4(instance.ipv4)
  }
  // 纯 IPv6 模式：优先显示独立 IPv6
  if (networkMode === 'ipv6_only' && instance.ipv6) {
    return instance.ipv6
  }
  return maskIpv4(instance.ipv4)
}

// 从镜像名称提取发行版标识（用于 DistroIcon 组件）
function getDistroFromName(name: string): string {
  const lowerName = (name || '').toLowerCase()
  const distros = ['almalinux', 'alma', 'alpine', 'arch', 'centos', 'debian', 'fedora', 'gentoo', 'kali', 'mint', 'opensuse', 'suse', 'oracle', 'redhat', 'rhel', 'rockylinux', 'rocky', 'ubuntu', 'void']
  for (const distro of distros) {
    if (lowerName.includes(distro)) return distro
  }
  return 'linux'
}

// 获取付费实例的图标类型（根据节点名称判断）
// 返回 'pro' | 'prime' | 'peer' | null
function getPaidIconType(instance: Instance): 'pro' | 'prime' | 'peer' | null {
  // 只有付费实例才显示付费图标
  if (!instance.packagePlanId) return null
  
  // 如果节点名称以 PEER 开头（不区分大小写），则是托管实例，显示 peer 图标
  const hostName = instance.host?.name || ''
  if (/^PEER\d/i.test(hostName)) {
    return 'peer'
  }
  
  // 根据实例类型判断：虚拟机显示 prime，容器显示 pro
  return instance.instanceType === 'vm' ? 'prime' : 'pro'
}

// 格式化镜像名称：优先使用 imageName，否则去掉 images: 前缀
function formatImageName(image: string, imageName?: string | null): string {
  if (imageName) return imageName
  return image?.replace(/^images:/, '') || ''
}

function getInstanceTypeLabel(instance: Instance): string {
  const key = `instance.instanceType.${instance.instanceType === 'vm' ? 'vm' : 'container'}`
  const translated = t(key)
  return translated === key ? (instance.instanceType === 'vm' ? 'KVM' : 'LXC') : translated
}

function getHostName(instance: Instance): string {
  return instance.host?.name || t('dashboard.unknownHost')
}

function getStatusKey(instance: Instance): string {
  return instance.status?.toLowerCase() || 'unknown'
}

const { t, locale } = useI18n()
const authStore = useAuthStore()
const configStore = useConfigStore()
const themeStore = useThemeStore()
void configStore.loadPublicConfig()

const footerTelegramLink = computed(() => {
  const link = configStore.footerTelegramLink?.trim()
  return link || null
})

function getTimeGreeting(): string {
  const hour = new Date().getHours()
  if (hour < 12) return t('dashboard.greeting.morning')
  if (hour < 18) return t('dashboard.greeting.afternoon')
  return t('dashboard.greeting.evening')
}

const instances = ref<Instance[]>([])
const balanceOverview = ref<UserBalance | null>(null)
const balanceTime = ref('')
const memberAvailable = ref(false)
const pointsAvailable = ref(false)
const total = ref(0)
const hasInstances = ref(false)
const forecast = ref<RenewalForecast>()
const pending = ref<number>()
const failures = ref<number>()
const refreshing = ref(false)
const stale = ref<string[]>([])
const updated = ref('')
const { pins, recent, pin, reload } = useInstanceHistory(() => authStore.user?.id)
const order = ref<'list' | 'pinned' | 'activity' | 'alerts'>('list')
const userVipLevel = ref(0)
const userVipBadgeStyle = ref<VipBadgeStyle | null>(null)
const userVipProgress = ref<VipLevelProgress | null>(null)
const userPoints = ref(0)
const loading = ref(true)
const loadError = ref('')

let refreshInterval: ReturnType<typeof setInterval> | undefined
let generation = 0
let active = false
let detailRefreshAt = 0

function pause() {
  generation++
  refreshing.value = false
  clearInterval(refreshInterval)
  refreshInterval = undefined
}
function start() {
  if (!active || document.hidden || refreshInterval !== undefined || !authStore.isAuthenticated) return
  reload()
  refreshInterval = setInterval(() => { void loadData(false) }, 15000)
  void loadData()
}
function visibility() {
  if (document.hidden) pause()
  else start()
}
function activate() {
  active = true
  start()
}
onMounted(() => {
  document.addEventListener('visibilitychange', visibility)
  activate()
})
onActivated(activate)
onDeactivated(() => { active = false; pause() })
onUnmounted(() => {
  active = false
  pause()
  document.removeEventListener('visibilitychange', visibility)
})
watch(() => authStore.user?.id, () => {
  pause()
  instances.value = []
  hasInstances.value = memberAvailable.value = pointsAvailable.value = false
  total.value = userVipLevel.value = userPoints.value = 0
  userVipBadgeStyle.value = userVipProgress.value = null
  balanceOverview.value = null
  stale.value = []
  balanceTime.value = updated.value = loadError.value = ''
  forecast.value = pending.value = failures.value = undefined
  loading.value = true
  start()
})

async function loadData(force = true): Promise<void> {
  if (!active || document.hidden || refreshing.value || !authStore.isAuthenticated) return
  const request = generation
  refreshing.value = true
  const time = () => new Date().toLocaleTimeString(locale.value)
  async function read<T>(name: string, getData: () => Promise<T>, apply: (data: T) => void) {
    try {
      const value = await getData()
      if (request !== generation) return
      apply(value)
      stale.value = stale.value.filter(key => key !== name)
    } catch (err) {
      if (request !== generation) return
      if (!stale.value.includes(name)) stale.value.push(name)
      if (name === 'instances') loadError.value = t('common.loadFailed')
      const error = err as { response?: { status?: number }; code?: string }
      if (error.response?.status === 401 || error.code === 'UNAUTHORIZED') pause()
    }
  }

  const jobs = [
    read('instances', () => api.instances.list({ page: 1, pageSize: 1000 }), result => {
      const rows = (result as unknown as { instances?: Instance[] }).instances
      if (!Array.isArray(rows)) throw new Error('Missing instance list')
      instances.value = rows
      total.value = Math.max(rows.length, Number(result.total) || 0)
      hasInstances.value = true
      updated.value = time()
      loadError.value = ''
    }).finally(() => { if (request === generation) loading.value = false }),
    read('balance', () => api.billing.getUserBalance(), result => {
      if (!Number.isFinite(result.balance?.balance)) throw new Error('Missing balance')
      balanceOverview.value = result.balance
      balanceTime.value = time()
    })
  ]
  // Account badges, forecasts and work queues need not be polled every 15 seconds.
  if (force || Date.now() >= detailRefreshAt) {
    detailRefreshAt = Date.now() + 60000
    jobs.push(
      read('account', () => api.auth.me(), result => {
        if (authStore.user && result.user?.id === authStore.user.id) authStore.user.username = result.user.username
      }),
      read('member', () => api.vipLevels.getMyOverview(), vip => {
        userVipLevel.value = normalizeVipLevel(vip.userVipLevel)
        userVipBadgeStyle.value = userVipLevel.value > 0 ? normalizeVipBadgeStyle(vip.userVipBadgeStyle, userVipLevel.value) : null
        userVipProgress.value = vip.userVipProgress || null
        memberAvailable.value = true
      }),
      read('points', () => api.entertainment.getPoints(), result => {
        if (result.points == null || !Number.isFinite(Number(result.points))) throw new Error('Missing points')
        userPoints.value = Number(result.points)
        pointsAvailable.value = true
      }),
      read('renewal', () => api.operations.renewalForecast(7), result => { forecast.value = result }),
      read('orders', () => api.orders.list({ type: 'recharge', status: 'pending', page: 1, pageSize: 1 }),
        result => { pending.value = result.total }),
      read('tasks', () => api.operations.tasks({ page: 1, pageSize: 1, status: 'FAILED' }),
        result => { failures.value = result.total })
    )
  }
  await Promise.all(jobs)
  if (request === generation) refreshing.value = false
}

const stats = computed(() => {
  const all = instances.value
  // 后端返回的状态值可能是首字母大写（Running, Stopped）或小写（running, stopped）
  // 使用 toLowerCase() 进行大小写不敏感的比较
  return {
    total: total.value,
    running: all.filter(i => getStatusKey(i) === 'running').length,
    stopped: all.filter(i => getStatusKey(i) === 'stopped').length,
    creating: all.filter(i => getStatusKey(i) === 'creating').length
  }
})

const recentInstances = computed(() => {
  const ids = order.value === 'pinned' ? pins.value : order.value === 'activity' ? recent.value : null
  if (ids) return ids.flatMap(id => instances.value.filter(instance => instance.id === id))
  if (order.value === 'alerts') {
    const alert = (row: Instance) => Number(['error', 'suspended', 'creating'].includes(getStatusKey(row)))
    return [...instances.value].sort((a, b) => alert(b) - alert(a)).slice(0, 5)
  }
  return instances.value.slice(0, 5)
})
const needsAttention = computed(() => forecast.value?.items.length || pending.value || failures.value || stats.value.creating)
const statusOverviewItems = computed(() => [
  {
    key: 'running',
    label: t('dashboard.runningInstances'),
    value: stats.value.running,
    className: themeStore.isDark ? 'bg-emerald-500/12 text-emerald-300' : 'bg-emerald-50 text-emerald-700'
  },
  {
    key: 'stopped',
    label: t('dashboard.stoppedInstances'),
    value: stats.value.stopped,
    className: themeStore.isDark ? 'bg-slate-500/12 text-slate-300' : 'bg-slate-100 text-slate-700'
  }
])

const instanceTypeStats = computed(() => {
  const vm = instances.value.filter(instance => instance.instanceType === 'vm').length
  return {
    vm,
    container: Math.max(instances.value.length - vm, 0)
  }
})

const balanceSummaryItems = computed(() => [
  {
    label: t('dashboard.totalRecharge'),
    value: balanceOverview.value ? formatCurrency(balanceOverview.value.totalRecharge) : '—'
  },
  {
    label: t('dashboard.totalConsume'),
    value: balanceOverview.value ? formatCurrency(balanceOverview.value.totalConsume) : '—'
  },
  {
    label: t('dashboard.userPoints'),
    value: pointsAvailable.value ? formatPoints(userPoints.value) : '—'
  }
])

const accountPanelHint = computed(() => t('dashboard.walletHint'))

const memberBadgeStyle = computed(() => userVipLevel.value > 0 ? getVipBadgeInlineStyle(userVipBadgeStyle.value) : undefined)

const memberBadgeClass = computed(() => userVipLevel.value > 0
  ? 'border shadow-sm'
  : themeStore.isDark
    ? 'border border-gray-700 bg-gray-800 text-gray-300'
    : 'border border-gray-200 bg-gray-100 text-gray-700'
)

const instanceListSummary = computed(() => t('dashboard.instanceListSummary', {
  count: Math.min(recentInstances.value.length, instances.value.length),
  total: total.value
}))

const vipProgressPercent = computed(() => {
  const progress = Number(userVipProgress.value?.progress || 0)
  return Math.max(0, Math.min(100, Math.round(progress)))
})

const vipProgressStyle = computed(() => ({ width: `${vipProgressPercent.value}%` }))

const vipProgressTargetText = computed(() => {
  const progress = userVipProgress.value
  if (!progress) return t('dashboard.vipProgressUnavailable')
  if (progress.nextLevel) {
    return t('dashboard.vipProgressToNext', {
      current: formatUserVipLevel(progress.currentLevel),
      next: formatUserVipLevel(progress.nextLevel)
    })
  }
  return progress.isMaxLevel ? t('dashboard.vipProgressMaxed') : t('dashboard.vipProgressNoRule')
})

const vipProgressHint = computed(() => {
  const progress = userVipProgress.value
  if (!progress?.nextLevel) return t('dashboard.vipProgressStableHint')
  if (progress.userMetric) {
    const metric = progress.conditions[0]?.metric
      ? getVipProgressMetricLabel(progress.conditions[0].metric)
      : t('dashboard.memberLevel')
    return t('dashboard.vipProgressSingleMetricHint', {
      level: formatUserVipLevel(progress.nextLevel),
      metric
    })
  }
  const key = progress.conditionMode === 'all' ? 'dashboard.vipProgressAllHint' : 'dashboard.vipProgressAnyHint'
  return t(key, { level: formatUserVipLevel(progress.nextLevel) })
})

const vipProgressConditions = computed(() => userVipProgress.value?.conditions || [])

const vipProgressConditionGridClass = computed(() => vipProgressConditions.value.length === 1
  ? 'grid-cols-1'
  : 'sm:grid-cols-2'
)

function formatCurrency(amount: number): string {
  return Number.isFinite(amount) ? `¥${amount.toFixed(2)}` : '—'
}

function formatPoints(points: number): string {
  const normalized = Number.isFinite(points) ? Math.max(points, 0) : 0
  return Math.floor(normalized).toLocaleString()
}

function getVipProgressMetricLabel(metric: VipProgressMetric): string {
  const keyMap: Record<VipProgressMetric, string> = {
    totalRecharge: 'dashboard.vipMetricTotalRecharge',
    totalConsume: 'dashboard.vipMetricTotalConsume',
    totalHostingIncome: 'dashboard.vipMetricTotalHostingIncome',
    instanceCount: 'dashboard.vipMetricInstanceCount'
  }
  return t(keyMap[metric])
}

function isVipCountMetric(metric: VipProgressMetric): boolean {
  return metric === 'instanceCount'
}

function formatVipProgressValue(condition: VipProgressCondition, value: number): string {
  return isVipCountMetric(condition.metric) ? String(Math.floor(value)) : formatCurrency(value)
}

function formatVipProgressRemaining(condition: VipProgressCondition): string {
  if (condition.matched) return t('dashboard.vipProgressConditionMet')
  if (isVipCountMetric(condition.metric)) {
    return String(Math.ceil(condition.remaining))
  }
  return formatCurrency(condition.remaining)
}

function normalizeVipLevel(level: unknown): number {
  const parsed = Number(level)
  return Number.isFinite(parsed) && parsed > 0 ? Math.floor(parsed) : 0
}

function formatUserVipLevel(level: unknown): string {
  const normalizedLevel = normalizeVipLevel(level)
  return normalizedLevel > 0 ? `VIP${normalizedLevel}` : t('dashboard.memberLevelBasic')
}

const greetingTitle = computed(() => {
  const username = authStore.user?.username || t('common.user')
  const level = normalizeVipLevel(userVipLevel.value)
  if (level <= 0) {
    return t('dashboard.greeting.basicUser', { username })
  }

  return t('dashboard.greeting.memberUser', {
    level: formatUserVipLevel(level),
    username
  })
})

const greetingText = computed(() => t('dashboard.greeting.full', {
  greeting: getTimeGreeting(),
  member: greetingTitle.value
}))

</script>

<template>
  <div class="kawaii-page nimbus-dashboard space-y-4">
    <!-- 页头：问候语 + 主 CTA -->
    <header class="page-header flex flex-wrap items-center justify-between gap-3">
      <div class="min-w-0">
        <h1 class="page-title">{{ greetingText }}</h1>
        <p class="page-description">{{ t('dashboard.resourceOverview') }}</p>
      </div>
      <div class="flex max-w-full items-center gap-2">
        <a
          v-if="footerTelegramLink"
          :href="footerTelegramLink"
          target="_blank"
          rel="noopener noreferrer"
          class="btn-ghost shrink-0"
          title="Telegram"
          aria-label="Telegram"
        >
          <svg class="h-4 w-4" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
            <path d="M11.944 0A12 12 0 0 0 0 12a12 12 0 0 0 12 12 12 12 0 0 0 12-12A12 12 0 0 0 12 0a12 12 0 0 0-.056 0zm4.962 7.224c.1-.002.321.023.465.14a.506.506 0 0 1 .171.325c.016.093.036.306.02.472-.18 1.898-.962 6.502-1.36 8.627-.168.9-.499 1.201-.82 1.23-.696.065-1.225-.46-1.9-.902-1.056-.693-1.653-1.124-2.678-1.8-1.185-.78-.417-1.21.258-1.91.177-.184 3.247-2.977 3.307-3.23.007-.032.014-.15-.056-.212s-.174-.041-.249-.024c-.106.024-1.793 1.14-5.061 3.345-.48.33-.913.49-1.302.48-.428-.008-1.252-.241-1.865-.44-.752-.245-1.349-.374-1.297-.789.027-.216.325-.437.893-.663 3.498-1.524 5.83-2.529 6.998-3.014 3.332-1.386 4.025-1.627 4.476-1.635z" />
          </svg>
        </a>
        <RouterLink :to="instanceCreatePath()" class="btn-primary">
          <svg class="h-4 w-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
            <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M12 4v16m8-8H4" />
          </svg>
          {{ configStore.freeSiteMode ? freeSiteCopy.dashboardNewInstance : $t('dashboard.newInstance') }}
        </RouterLink>
      </div>
    </header>

    <div v-if="stale.length" role="alert" class="card p-4 flex flex-wrap items-center justify-between gap-2 text-sm">
      <span>{{ t('workspaceUX.retry') }}</span>
      <button type="button" class="btn-secondary btn-sm" :disabled="refreshing" @click="loadData()">{{ t('operations.retry') }}</button>
    </div>
    <section v-if="needsAttention" class="card p-4 sm:p-5">
      <h2 class="font-semibold mb-3">{{ t('workspaceUX.todo') }}</h2>
      <div class="flex flex-wrap items-center gap-2 text-sm">
        <RouterLink v-if="forecast && forecast.shortfall > 0" class="btn-secondary text-amber-700 dark:text-amber-400" :to="walletPath()">
          {{ t('operations.shortfall') }} · {{ formatCurrency(forecast.shortfall) }}
        </RouterLink>
        <RouterLink v-if="pending" class="btn-secondary" :to="{ name: 'orders', query: { type: 'recharge', status: 'pending' } }">
          {{ t('workspaceUX.pending') }} · {{ pending }}
        </RouterLink>
        <RouterLink v-if="failures" class="btn-secondary" :to="{ name: 'tasks', query: { status: 'FAILED' } }">
          {{ t('workspaceUX.failures') }} · {{ failures }}
        </RouterLink>
        <RouterLink v-if="stats.creating" class="btn-secondary" :to="{ name: 'tasks', query: { kind: 'create' } }">{{ t('workspaceUX.progress') }}</RouterLink>
      </div>
      <details v-if="forecast?.items.length" class="mt-3" open>
        <summary class="text-sm font-semibold cursor-pointer">{{ t('workspaceUX.due') }} · {{ forecast.items.length }}</summary>
        <ul class="mt-2 max-h-40 overflow-y-auto divide-y divide-themed text-sm">
          <li v-for="item in forecast.items" :key="item.instanceId + item.dueAt" class="flex flex-wrap justify-between gap-1 py-2">
            <RouterLink :to="instanceDetailPath(item.instanceId)" class="underline font-medium break-all">{{ item.name }}</RouterLink>
            <RouterLink :to="{ path: instanceDetailPath(item.instanceId), query: { renew: '1' } }"
              class="btn-secondary btn-sm" :aria-label="t('instance.subscription.renew') + ' · ' + item.name">
              {{ t('instance.subscription.renew') }}
            </RouterLink>
            <span class="text-themed-muted">{{ new Date(item.dueAt).toLocaleString(locale) }} · {{ t('operations.autoRenew') }} {{ t(item.autoRenew ? 'common.yes' : 'common.no') }} · {{ formatCurrency(item.amount) }}</span>
          </li>
        </ul>
      </details>
    </section>
    <div v-if="instances.length < total" class="text-sm text-themed-muted" role="status">
      {{ t('workspaceUX.partial', { count: instances.length, total }) }}
    </div>

    <section class="nimbus-card grid overflow-hidden xl:grid-cols-[minmax(0,1fr)_19rem]">
      <div class="min-w-0 space-y-3 p-3 sm:p-5">
        <div class="flex flex-wrap items-center justify-between gap-2">
          <h2 class="text-sm font-semibold sm:text-base">{{ t('dashboard.resourceUsage') }}</h2>
          <span v-if="hasInstances" class="text-xs text-themed-muted">{{ t('workspaceUX.recent', { time: updated }) }}</span>
        </div>
        <div class="grid gap-3 sm:grid-cols-3">
          <DashboardStat
            :icon="Server" tone="blue" :label="t('dashboard.totalInstances')"
            :value="hasInstances ? stats.total : '—'"
          >
            {{ t('dashboard.stoppedInstances') }} · {{ hasInstances ? stats.stopped : '—' }}
          </DashboardStat>
          <DashboardStat
            :icon="Activity" tone="emerald" :label="t('dashboard.runningInstances')"
            :value="hasInstances ? stats.running : '—'"
          >
            {{ t('dashboard.totalInstances') }} · {{ hasInstances ? stats.total : '—' }}
            <div v-if="hasInstances && stats.total" class="nimbus-bar mt-2" aria-hidden="true">
              <div class="nimbus-bar-fill nimbus-bar-fill--ok" :style="{ width: 100 * stats.running / stats.total + '%' }"></div>
            </div>
          </DashboardStat>
          <DashboardStat
            :icon="Coins" tone="amber" :label="t('dashboard.userPoints')"
            :value="pointsAvailable ? formatPoints(userPoints) : '—'"
          >
            {{ t('dashboard.memberLevel') }} · {{ memberAvailable ? formatUserVipLevel(userVipLevel) : '—' }}
          </DashboardStat>
        </div>
      </div>
      <div class="wallet-summary flex min-w-0 flex-col justify-between gap-3 border-t p-3 sm:p-5 xl:border-l xl:border-t-0">
        <div class="flex flex-wrap items-center justify-between gap-2 text-xs text-themed-muted">
          <h2 class="flex items-center gap-1.5 font-medium">
            <Wallet :size="15" aria-hidden="true" />{{ t('dashboard.balance') }}
          </h2>
          <span v-if="balanceTime">{{ t('workspaceUX.recent', { time: balanceTime }) }}</span>
        </div>
        <div>
          <p class="nimbus-metric-value font-mono text-xl font-semibold tracking-tight tabular-nums sm:text-2xl">
            {{ balanceOverview ? formatCurrency(balanceOverview.balance) : '—' }}
          </p>
          <p v-if="stale.includes('balance')" role="status" class="text-sm text-rose-600 dark:text-rose-400">{{ t('common.loadFailed') }}</p>
        </div>
        <dl class="grid grid-cols-2 gap-2">
          <div v-for="item in balanceSummaryItems.slice(0, 2)" :key="item.label" class="wallet-total">
            <dt class="text-xs text-themed-muted">{{ item.label }}</dt>
            <dd class="mt-1 text-sm font-semibold tabular-nums">{{ item.value }}</dd>
          </div>
        </dl>
        <RouterLink :to="walletPath()" class="btn-primary flex w-full !justify-between">
          {{ t('nav.wallet') }}<ArrowRight :size="16" aria-hidden="true" />
        </RouterLink>
      </div>
    </section>

    <section class="nimbus-card overflow-hidden">
      <div class="nimbus-panel-head flex flex-wrap items-center justify-between gap-3 border-b p-3 sm:px-5 sm:py-4">
        <div>
          <h2 class="text-sm font-semibold sm:text-base">{{ t('dashboard.myInstances') }}</h2>
          <p v-if="hasInstances" class="mt-1 text-xs text-themed-muted">{{ instanceListSummary }}</p>
        </div>
        <div class="flex max-w-full flex-wrap items-center gap-2">
          <select v-model="order" class="input !w-auto max-w-full" :aria-label="t('dashboard.myInstances')">
            <option v-for="key in ['list', 'pinned', 'activity', 'alerts']" :key="key" :value="key">{{ t(`workspaceUX.${key}`) }}</option>
          </select>
          <RouterLink :to="instancesPath()" class="btn-secondary">
            {{ t('dashboard.viewAll') }}<ArrowRight :size="16" aria-hidden="true" />
          </RouterLink>
        </div>
      </div>

      <div v-if="loading" class="space-y-3 p-4 sm:p-5">
        <div
          v-for="i in 3"
          :key="i"
          class="nimbus-inner rounded-xl border p-4"
        >
          <div class="flex flex-col gap-3 lg:flex-row lg:items-center lg:justify-between">
            <div class="flex items-center gap-3">
              <Skeleton type="circle" size="44px" />
              <div class="min-w-0 flex-1 space-y-2">
                <Skeleton type="line" width="150px" height="15px" />
                <Skeleton type="line" width="210px" height="11px" />
              </div>
            </div>
            <div class="flex flex-wrap gap-2 lg:justify-end">
              <Skeleton v-for="metric in 3" :key="metric" type="line" width="74px" height="28px" />
            </div>
          </div>
        </div>
      </div>

      <div v-else-if="instances.length === 0 && !loadError" class="p-5 text-center sm:p-10">
        <div class="nimbus-empty-icon mx-auto mb-4 flex h-16 w-16 items-center justify-center rounded-2xl">
          <svg class="h-8 w-8" fill="none" stroke="currentColor" viewBox="0 0 24 24" aria-hidden="true">
            <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M5 12h14M5 12a2 2 0 01-2-2V6a2 2 0 012-2h14a2 2 0 012 2v4a2 2 0 01-2 2M5 12a2 2 0 00-2 2v4a2 2 0 002 2h14a2 2 0 002-2v-4a2 2 0 00-2-2" />
          </svg>
        </div>
        <p class="mb-2 text-sm text-themed-muted">{{ $t('dashboard.noInstances') }}</p>
        <p class="mb-4 text-sm">{{ t('workspaceUX.welcome') }}</p>
        <div class="flex flex-wrap justify-center gap-4 mb-4 text-sm">
          <RouterLink :to="marketPath()" class="underline">{{ t('publicSite.actions.browseProducts') }}</RouterLink>
          <RouterLink :to="helpPath()" class="underline">{{ t('nav.help') }}</RouterLink>
        </div>
        <RouterLink :to="instanceCreatePath()" class="btn-primary btn-sm">{{ configStore.freeSiteMode ? freeSiteCopy.dashboardCreateFirst : $t('dashboard.createFirst') }}</RouterLink>
      </div>

      <div v-else-if="loadError && !hasInstances" class="p-5 text-center sm:p-10">
        <div class="mx-auto mb-4 flex h-16 w-16 items-center justify-center rounded-2xl border border-red-500/20 bg-red-500/10 text-red-500">
          <svg class="h-8 w-8" fill="none" stroke="currentColor" viewBox="0 0 24 24" aria-hidden="true">
            <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M12 9v4m0 4h.01M10.29 3.86 1.82 18a2 2 0 0 0 1.71 3h16.94a2 2 0 0 0 1.71-3L13.71 3.86a2 2 0 0 0-3.42 0Z" />
          </svg>
        </div>
        <h3 class="mb-2 text-lg font-medium text-themed">{{ $t('common.loadFailed') }}</h3>
        <p class="mb-4 break-words text-sm text-themed-muted">{{ loadError }}</p>
        <button class="btn-primary btn-sm" @click="loadData()">{{ $t('common.retry') }}</button>
      </div>

      <div v-else class="space-y-2.5 p-3 sm:p-5">
        <p v-if="!recentInstances.length" class="p-3 text-sm text-themed-muted">{{ t('operations.empty') }}</p>
        <div v-for="instance in recentInstances" :key="instance.id">
        <RouterLink
          :to="instanceDetailPath(instance.id)"
          class="nimbus-row group relative block rounded-md border p-3 sm:p-4"
        >
          <div class="flex flex-col gap-3 lg:flex-row lg:items-center lg:justify-between">
            <div class="min-w-0 flex-1">
              <div class="flex items-start gap-3">
                <div class="nimbus-row-icon flex h-11 w-11 flex-shrink-0 items-center justify-center overflow-hidden rounded-xl sm:h-12 sm:w-12">
                  <InstanceDisplayIcon
                    v-if="instance.iconBadgeId || getPaidIconType(instance)"
                    :badge-id="instance.iconBadgeId"
                    :fallback-icon="getPaidIconType(instance)"
                    :alt="instance.name"
                    :size="48"
                  />
                  <DistroIcon
                    v-else
                    :distro="getDistroFromName(instance.image)"
                    :size="26"
                  />
                </div>

                <div class="min-w-0 flex-1">
                  <div class="flex flex-wrap items-center gap-2">
                    <span class="nimbus-row-name max-w-full truncate text-sm" :title="instance.name">{{ instance.name }}</span>
                    <span :class="['badge inline-flex items-center gap-1 rounded-full px-1.5 py-0.5 text-[10px] sm:text-[11px] flex-shrink-0', getStatusInfo(instance.status, t).class]">
                      <span :class="['h-1.5 w-1.5 rounded-full', getStatusInfo(instance.status, t).dot]"></span>
                      {{ getStatusInfo(instance.status, t).label }}
                    </span>
                    <span class="nimbus-chip-idle inline-flex items-center rounded-md px-1.5 py-0.5 text-[10px] font-medium sm:text-[11px]">
                      {{ getInstanceTypeLabel(instance) }}
                    </span>
                  </div>

                  <div class="mt-1.5 flex flex-wrap items-center gap-x-2 gap-y-1 text-xs text-themed-muted">
                    <span class="max-w-[14rem] truncate font-mono sm:max-w-[22rem]">{{ formatImageName(instance.image, (instance as any).imageName) }}</span>
                    <span class="nimbus-dot">•</span>
                    <span class="font-mono tabular-nums text-themed">CPU {{ instance.cpu }}%</span>
                    <span class="nimbus-dot">•</span>
                    <span class="font-mono text-themed">{{ formatMemory(instance.memory) }}</span>
                    <span class="nimbus-dot">•</span>
                    <span class="font-mono text-themed">{{ formatDisk(instance.disk) }}</span>
                  </div>

                  <div class="nimbus-load mt-2.5 max-w-md">
                    <div
                      class="nimbus-load-fill"
                      :class="{
                        'nimbus-load-fill--danger': instance.cpu > 85,
                        'nimbus-load-fill--warn': instance.cpu > 60 && instance.cpu <= 85
                      }"
                      :style="{ width: Math.min(Math.max(instance.cpu, 0), 100) + '%' }"
                    ></div>
                  </div>
                </div>
              </div>
            </div>

            <div class="flex min-w-0 flex-wrap items-center gap-2 lg:max-w-[48%] lg:justify-end lg:pl-4">
              <span class="nimbus-meta-chip inline-flex max-w-full items-center gap-1.5 rounded-lg px-2 py-1 text-[11px]">
                <FlagIcon :code="instance.host?.country_code || instance.hostCountryCode || 'us'" size="xs" />
                <span class="max-w-[8rem] truncate">{{ getHostName(instance) }}</span>
              </span>
              <span class="nimbus-meta-chip inline-flex max-w-full items-center rounded-lg px-2 py-1 text-[11px] font-mono">
                {{ getDisplayIp(instance) || $t('dashboard.noPublicIp') }}
              </span>
              <div class="nimbus-row-chevron hidden h-9 w-9 items-center justify-center rounded-lg lg:flex">
                <svg class="h-4 w-4 transition-transform group-hover:translate-x-0.5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                  <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M9 5l7 7-7 7" />
                </svg>
              </div>
            </div>
          </div>
        </RouterLink>
        <div class="mt-1 mb-3 flex flex-wrap justify-end gap-1">
          <button type="button" class="btn-ghost btn-sm" :aria-pressed="pins.includes(instance.id)"
            :aria-label="t(pins.includes(instance.id) ? 'workspaceUX.unpin' : 'workspaceUX.pin') + ' ' + instance.name" @click="pin(instance.id)">
            <PinOff v-if="pins.includes(instance.id)" :size="14" aria-hidden="true" />
            <Pin v-else :size="14" aria-hidden="true" />
            {{ t(pins.includes(instance.id) ? 'workspaceUX.unpin' : 'workspaceUX.pin') }}
          </button>
          <RouterLink v-if="getStatusKey(instance) === 'running'" class="btn-ghost btn-sm"
            :to="{ path: terminalPath(), query: { instanceId: instance.id } }">
            <SquareTerminal :size="14" aria-hidden="true" />{{ t('nav.terminal') }}
          </RouterLink>
        </div>
        </div>
      </div>

      <div v-if="instances.length > 5" class="nimbus-panel-foot border-t px-5 py-3 text-center">
        <RouterLink :to="instancesPath()" class="nimbus-link text-sm">
          {{ $t('dashboard.viewAllInstancesWithCount', { count: total }) }} →
        </RouterLink>
      </div>
    </section>
    <details class="space-y-3">
      <summary class="font-medium cursor-pointer">{{ t('workspaceUX.more') }}</summary>
    <!-- 两栏：账户总览（含会员进度） + 实例状态分布 -->
    <section class="grid gap-4 lg:grid-cols-3">
      <!-- 左：账户总览 -->
      <div class="nimbus-card min-w-0 p-3 sm:p-5 lg:col-span-2">
        <div class="flex items-start justify-between gap-3">
          <div class="min-w-0">
            <div class="nimbus-eyebrow">{{ t('dashboard.accountOverview') }}</div>
            <p class="mt-3 text-sm tabular-nums">{{ t('workspaceUX.freeze') }} · {{ balanceOverview ? formatCurrency(balanceOverview.frozen) : '—' }}</p>
            <p class="text-sm tabular-nums">{{ t('workspaceUX.preview') }} · {{ forecast ? formatCurrency(forecast.total) : '—' }}</p>
            <div class="mt-2 text-sm text-themed-muted">{{ accountPanelHint }}</div>
          </div>
          <span
            class="inline-flex max-w-[11rem] items-center rounded-full px-3 py-1.5 text-sm font-bold"
            :class="memberBadgeClass"
            :style="memberBadgeStyle"
          >
            {{ memberAvailable ? formatUserVipLevel(userVipLevel) : '—' }}
          </span>
        </div>

        <div class="mt-5 grid grid-cols-1 gap-2.5 sm:grid-cols-3">
          <div
            v-for="item in balanceSummaryItems"
            :key="item.label"
            class="nimbus-inner rounded-xl border px-3.5 py-3"
          >
            <div class="text-xs text-themed-muted">{{ item.label }}</div>
            <div class="mt-1 text-sm font-semibold text-themed">{{ item.value }}</div>
          </div>
        </div>

        <div v-if="memberAvailable" class="nimbus-inner mt-4 rounded-xl border p-4">
          <div class="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between">
            <div class="min-w-0">
              <div class="text-sm font-semibold text-themed">{{ t('dashboard.vipProgressTitle') }}</div>
              <div class="mt-1 text-xs text-themed-muted">{{ vipProgressTargetText }}</div>
            </div>
            <div class="nimbus-pct inline-flex flex-shrink-0 items-center rounded-full px-2.5 py-1 text-xs font-bold font-mono tabular-nums">
              {{ vipProgressPercent }}%
            </div>
          </div>

          <div class="nimbus-bar nimbus-bar--lg mt-4">
            <div class="nimbus-bar-fill" :style="vipProgressStyle"></div>
          </div>
          <div class="mt-2 text-xs text-themed-muted">{{ vipProgressHint }}</div>

          <div v-if="vipProgressConditions.length > 0" class="mt-4 grid gap-2" :class="vipProgressConditionGridClass">
            <div
              v-for="condition in vipProgressConditions"
              :key="condition.metric"
              class="nimbus-inner rounded-xl border px-3.5 py-3"
            >
              <div class="flex items-center justify-between gap-2">
                <span class="text-xs font-medium text-themed-muted">{{ getVipProgressMetricLabel(condition.metric) }}</span>
                <span
                  class="rounded-full px-2 py-0.5 text-[11px] font-semibold font-mono tabular-nums"
                  :class="condition.matched ? 'nimbus-chip-ok' : 'nimbus-chip-idle'"
                >
                  {{ condition.progress }}%
                </span>
              </div>
              <div class="mt-3 grid gap-2 sm:grid-cols-3">
                <div class="wallet-total min-w-0">
                  <div class="text-[11px] text-themed-muted">{{ t('dashboard.vipProgressCurrent') }}</div>
                  <div class="mt-1 text-sm font-semibold text-themed font-mono tabular-nums">{{ formatVipProgressValue(condition, condition.current) }}</div>
                </div>
                <div class="wallet-total min-w-0">
                  <div class="text-[11px] text-themed-muted">{{ t('dashboard.vipProgressTarget') }}</div>
                  <div class="mt-1 text-sm font-semibold text-themed font-mono tabular-nums">{{ formatVipProgressValue(condition, condition.target) }}</div>
                </div>
                <div class="wallet-total min-w-0">
                  <div class="text-[11px] text-themed-muted">{{ t('dashboard.vipProgressRemaining') }}</div>
                  <div
                    class="mt-1 text-sm font-semibold font-mono tabular-nums"
                    :class="condition.matched ? 'nimbus-ok-text' : 'nimbus-remaining'"
                  >
                    {{ formatVipProgressRemaining(condition) }}
                  </div>
                </div>
              </div>
            </div>
          </div>
        </div>

      </div>

      <!-- 右：实例状态分布 -->
      <div class="nimbus-card flex min-w-0 flex-col p-3 sm:p-5">
        <div class="flex items-start justify-between gap-3">
          <div class="nimbus-eyebrow">{{ t('dashboard.instanceStatusOverview') }}</div>
          <RouterLink :to="instancesPath()" class="nimbus-link inline-flex items-center gap-1 text-xs font-medium">
            {{ t('dashboard.viewAll') }}
            <svg class="h-3.5 w-3.5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M9 5l7 7-7 7" />
            </svg>
          </RouterLink>
        </div>

        <div class="mt-3 flex items-end gap-2">
          <div class="nimbus-hero-value font-mono tabular-nums leading-none">{{ hasInstances ? stats.total : '—' }}</div>
          <div class="pb-1 text-sm text-themed-muted">{{ t('dashboard.totalInstances') }}</div>
        </div>

        <div class="mt-5 space-y-4">
          <div v-for="item in statusOverviewItems" :key="item.key">
            <div class="flex items-center justify-between text-xs">
              <span class="nimbus-sname text-themed-muted">
                <span class="nimbus-sdot" :class="item.key === 'running' ? 'nimbus-sdot--ok' : 'nimbus-sdot--faint'"></span>{{ item.label }}
              </span>
              <span class="font-mono tabular-nums text-themed">{{ item.value }}</span>
            </div>
            <div class="nimbus-bar mt-2">
              <div class="nimbus-bar-fill" :class="item.key === 'running' ? 'nimbus-bar-fill--ok' : 'nimbus-bar-fill--faint'" :style="{ width: (stats.total ? Math.round((item.value / stats.total) * 100) : 0) + '%' }"></div>
            </div>
          </div>
          <div>
            <div class="flex items-center justify-between text-xs">
              <span class="nimbus-sname text-themed-muted">
                <span class="nimbus-sdot nimbus-sdot--accent"></span>{{ t('dashboard.containerInstances') }}
              </span>
              <span class="font-mono tabular-nums text-themed">{{ instanceTypeStats.container }}</span>
            </div>
            <div class="nimbus-bar mt-2">
              <div class="nimbus-bar-fill" :style="{ width: (stats.total ? Math.round((instanceTypeStats.container / stats.total) * 100) : 0) + '%' }"></div>
            </div>
          </div>
          <div>
            <div class="flex items-center justify-between text-xs">
              <span class="nimbus-sname text-themed-muted">
                <span class="nimbus-sdot nimbus-sdot--faint"></span>{{ t('dashboard.vmInstances') }}
              </span>
              <span class="font-mono tabular-nums text-themed">{{ instanceTypeStats.vm }}</span>
            </div>
            <div class="nimbus-bar mt-2">
              <div class="nimbus-bar-fill nimbus-bar-fill--faint" :style="{ width: (stats.total ? Math.round((instanceTypeStats.vm / stats.total) * 100) : 0) + '%' }"></div>
            </div>
          </div>
        </div>
      </div>
    </section>

    </details>
  </div>
</template>
<style scoped>
.nimbus-dashboard {
  overflow-wrap: anywhere;
}

.nimbus-card {
  color: var(--foreground);
  border: 1px solid color-mix(in srgb, var(--border) 70%, transparent);
  border-radius: var(--radius);
  background: var(--card);
  box-shadow: var(--surface-shadow);
}

.nimbus-metric,
.nimbus-inner,
.wallet-total {
  background: color-mix(in srgb, var(--background) 60%, transparent);
  border-color: color-mix(in srgb, var(--border) 70%, transparent);
  box-shadow: none;
}

.wallet-summary {
  background: color-mix(in srgb, var(--muted) 40%, transparent);
  border-color: var(--border);
}

.wallet-total {
  padding: 0.5rem 0.625rem;
  border-radius: var(--radius);
}

.nimbus-eyebrow {
  font-size: 0.875rem;
  font-weight: 600;
}

.nimbus-hero-value {
  font-size: 1.5rem;
  font-weight: 600;
  letter-spacing: -0.025em;
}

.nimbus-bar, .nimbus-load {
  height: 0.375rem;
  border-radius: var(--radius);
  overflow: hidden;
  background: var(--muted);
}

.nimbus-bar--lg { height: 0.5rem; }
.nimbus-bar-fill, .nimbus-load-fill {
  height: 100%;
  border-radius: var(--radius);
  transition: width 200ms ease-out;
}

.nimbus-sname {
  display: inline-flex;
  align-items: center;
  gap: 0.5rem;
}
.nimbus-sdot {
  flex-shrink: 0;
  width: 0.4375rem;
  height: 0.4375rem;
  border-radius: 50%;
}

.nimbus-bar-fill, .nimbus-load-fill, .nimbus-sdot--accent { background: var(--chart-1); }
.nimbus-bar-fill--ok, .nimbus-sdot--ok { background: var(--chart-2); }
.nimbus-bar-fill--faint, .nimbus-sdot--faint { background: var(--muted-foreground); }
.nimbus-load-fill--warn { background: var(--warning); }
.nimbus-load-fill--danger { background: var(--destructive); }

.nimbus-chip-ok, .nimbus-ok-text { color: var(--success); }
.nimbus-chip-ok { background: color-mix(in srgb, var(--success) 10%, transparent); }
.nimbus-pct, .nimbus-remaining, .nimbus-link { color: var(--primary); }
.nimbus-pct { background: color-mix(in srgb, var(--primary) 10%, transparent); }
.nimbus-link:hover { text-decoration: underline; }

.nimbus-panel-head, .nimbus-panel-foot, .nimbus-row { border-color: var(--border); }
.nimbus-row { transition: background-color 150ms ease; }
.nimbus-row:hover { background: color-mix(in srgb, var(--muted) 40%, transparent); }
.nimbus-row-name { font-weight: 600; }
.nimbus-dot { color: var(--muted-foreground); }

.nimbus-row-icon,
.nimbus-meta-chip,
.nimbus-chip-idle,
.nimbus-row-chevron,
.nimbus-empty-icon {
  color: var(--muted-foreground);
  background: var(--muted);
}

@media (prefers-reduced-motion: reduce) {
  .nimbus-bar-fill, .nimbus-load-fill, .nimbus-row { transition: none; }
}
</style>
