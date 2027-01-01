<script setup lang="ts">
import { computed, onActivated, onDeactivated, onMounted, onUnmounted, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import {
  Activity, ClipboardList, Pin, PinOff, ReceiptText, RefreshCw, Server, Ticket, UsersRound, Wallet
} from 'lucide-vue-next'
import DashboardStat from '@/components/layout/DashboardStat.vue'
import api from '@/api/admin'
import { useAuthStore } from '@/stores/auth'
import { useToast } from '@/stores/toast'
import { formatDate } from '@/utils/formatters'
import { prefersOperations, saveOperationsPreference } from '@/utils/adminLanding'
import OperationsSummary from '@/components/admin/OperationsSummary.vue'

const { t, locale } = useI18n()
const auth = useAuthStore()
const toast = useToast()
const account = computed(() => auth.isAdmin && auth.isAuthenticated ? auth.user?.id : undefined)
const defaultHome = ref(false)
const active = ref(false)
const pin = ref('')
const loading = ref(false)
const checked = ref<Date>()
type Source = 'overview' | 'tasks' | 'tickets' | 'withdrawals' | 'aff'
const failed = ref<Source[]>([])
const stats = ref<Awaited<ReturnType<typeof api.admin.getStatisticsOverview>>['operations']>()
const review = ref<{ total: number; oldest?: string; instance?: number | null }>()
const waiting = ref<{ total: number; first?: string; ticketId?: number }>()
const withdrawals = ref<number>()
const referrals = ref<number>()
let sequence = 0

function setDefault() {
  if (!account.value) return
  if (saveOperationsPreference(account.value, !defaultHome.value)) defaultHome.value = !defaultHome.value
  else toast.error(t('opsUX.storageError'))
}

function pinCard(key: string) {
  if (!account.value) return
  pin.value = pin.value === key ? '' : key
  try {
    if (pin.value) localStorage.setItem('admin-pin:' + account.value, pin.value)
    else localStorage.removeItem('admin-pin:' + account.value)
  } catch { toast.error(t('opsUX.storageError')) }
}

async function refresh() {
  if (!account.value || !active.value) return
  const request = ++sequence
  loading.value = true
  failed.value = []
  const pending = { page: 1, pageSize: 1, status: 'pending' }
  const tasks = { page: 1, pageSize: 1, status: 'REVIEW_REQUIRED' }
  async function read<T>(key: Source, get: () => Promise<T>, apply: (data: T) => void) {
    try {
      const result = await get()
      if (request === sequence) apply(result)
    } catch {
      if (request === sequence) failed.value.push(key)
    }
  }
  await Promise.all([
    read('overview', () => api.admin.getStatisticsOverview(), res => { stats.value = res.operations }),
    read('tasks', async () => {
      const first = await api.operations.tasks(tasks)
      if (first.total <= 1 || request !== sequence) return first
      // The API sorts newest first. Only fetch the last row to show the oldest task.
      return api.operations.tasks({ ...tasks, page: first.total })
    }, res => { review.value = { total: res.total, oldest: res.items[0]?.createdAt, instance: res.items[0]?.instanceId } }),
    read('tickets', () => api.tickets.getMyHostTickets({ page: 1, pageSize: 1, status: 'active', queue: 'pending' }),
      res => { waiting.value = { total: res.total, first: res.tickets[0]?.updatedAt, ticketId: res.tickets[0]?.id } }),
    read('withdrawals', () => api.admin.getHostingWithdrawals(pending), res => { withdrawals.value = res.total }),
    read('aff', () => api.aff.adminGetWithdrawals(pending), res => { referrals.value = res.total })
  ])
  if (request === sequence) {
    checked.value = new Date()
    loading.value = false
  }
}

function start() {
  if (active.value || !account.value) return
  active.value = true
  defaultHome.value = prefersOperations(account.value)
  try { pin.value = localStorage.getItem('admin-pin:' + account.value) || '' } catch { pin.value = '' }
  void refresh()
}

function stop() {
  active.value = false
  sequence++
  loading.value = false
  stats.value = review.value = waiting.value = withdrawals.value = referrals.value = checked.value = undefined
}

watch(account, () => {
  const wasActive = active.value
  stop()
  if (wasActive) start()
})
onMounted(start)
onActivated(start)
onDeactivated(stop)
onUnmounted(stop)

const cards = computed(() => {
  const ops = stats.value
  return [
    { key: 'review', icon: ClipboardList, group: 'tasks', label: t('taskCenter.review'), count: review.value?.total, scope: t('opsUX.reviewScope'),
      to: { name: 'admin-tasks', query: { status: 'REVIEW_REQUIRED' } } },
    { key: 'agent', icon: Activity, group: 'overview', label: t('opsUX.stale'), count: ops?.infrastructure.agentsStale, scope: t('opsUX.agentScope'),
      to: { name: 'admin-tasks' } },
    { key: 'tickets', icon: Ticket, group: 'tickets', label: t('opsUX.waiting'), count: waiting.value?.total, scope: t('opsUX.ticketScope'),
      to: { name: 'admin-tickets', query: { tab: 'host', queue: 'pending' } } },
    { key: 'hosts', icon: Server, group: 'overview', label: t('opsUX.nonOnline'), count: ops ? ops.infrastructure.hostsTotal - ops.infrastructure.hostsOnline : undefined,
      scope: t('opsUX.hostScope'), to: { name: 'admin-my-hosts' } },
    { key: 'withdrawals', icon: Wallet, group: 'withdrawals', label: t('opsUX.pendingWithdrawals'), count: withdrawals.value, scope: t('opsUX.pendingScope'),
      to: { name: 'admin-hosting-withdrawals', query: { status: 'pending' } } },
    { key: 'orders', icon: ReceiptText, group: 'overview', label: t('opsUX.orders'), count: ops?.orders.needsAttention, scope: t('opsUX.orderScope'),
      to: { name: 'admin-orders', query: { type: 'recharge' } } },
    { key: 'referrals', icon: UsersRound, group: 'aff', label: t('opsUX.referrals'), count: referrals.value, scope: t('opsUX.pendingScope'),
      to: { name: 'admin-billing', query: { tab: 'affConversions' } } }
  ].sort((a, b) => Number(b.key === pin.value) - Number(a.key === pin.value) || Number(!!b.count) - Number(!!a.count))
})
</script>

<template>
  <div v-if="account" class="kawaii-page space-y-4 [overflow-wrap:anywhere]">
    <header class="page-header">
      <div>
        <h1 class="page-title">{{ t('opsUX.title') }}</h1>
        <p class="page-description">{{ t('opsUX.scope') }}</p>
        <p class="mt-1 text-sm text-themed-muted" role="status">
          {{ loading ? t('common.loading') : t('opsUX.checked', { time: formatDate(checked, locale) }) }}
        </p>
      </div>
      <div class="flex flex-wrap gap-2">
        <button class="btn btn-primary" :disabled="loading" @click="refresh">
          <RefreshCw :size="16" aria-hidden="true" />{{ t('common.refresh') }}
        </button>
        <button class="btn btn-secondary" :aria-pressed="defaultHome" @click="setDefault">{{ defaultHome ? t('opsUX.restoreDefault') : t('opsUX.setDefault') }}</button>
        <RouterLink class="btn btn-secondary" :to="{ name: 'admin-users' }">{{ t('nav.users') }}</RouterLink>
      </div>
    </header>
    <div class="grid gap-3 sm:grid-cols-2 xl:grid-cols-3 2xl:grid-cols-4">
      <DashboardStat
        v-for="card in cards" :key="card.key"
        :icon="card.icon" :label="card.label" :tone="card.count ? 'amber' : 'blue'"
        :value="loading ? '…' : card.count ?? '—'"
      >
        <template #label>
          <RouterLink :to="card.to" class="text-sm font-medium text-themed underline-offset-4 hover:underline">{{ card.label }}</RouterLink>
        </template>
        <template #action>
          <button
            type="button" class="btn btn-ghost shrink-0 !px-2" :aria-pressed="pin === card.key"
            :aria-label="t('opsUX.pin', { name: card.label })" :title="t('opsUX.pin', { name: card.label })"
            @click="pinCard(card.key)"
          >
            <PinOff v-if="pin === card.key" :size="16" aria-hidden="true" /><Pin v-else :size="16" aria-hidden="true" />
          </button>
        </template>
        <template v-if="failed.includes(card.group as Source)" #value>
          <p role="alert" class="text-sm text-rose-600 dark:text-rose-400">{{ t('operations.error') }}</p>
        </template>
        <template #default>
          <p>{{ card.scope }}</p>
          <template v-if="!loading && !failed.includes(card.group as Source)">
            <RouterLink v-if="card.key === 'review' && review?.instance" class="block text-sm underline" :to="{ name: 'admin-instance-detail', params: { id: review.instance } }">
              #{{ review.instance }} · {{ formatDate(review.oldest, locale) }}
            </RouterLink>
            <RouterLink v-if="card.key === 'tickets' && waiting?.ticketId" class="block text-sm underline" :to="{ name: 'admin-tickets', query: { tab: 'host', ticket: waiting.ticketId } }">
              #{{ waiting.ticketId }} · {{ formatDate(waiting.first, locale) }}
            </RouterLink>
          </template>
        </template>
      </DashboardStat>
    </div>
    <OperationsSummary v-if="active" :key="account" />
    <div class="flex flex-wrap gap-2">
      <RouterLink class="btn btn-secondary" :to="{ name: 'admin-tasks', query: { status: 'FAILED' } }">{{ t('opsUX.failedTasks') }}</RouterLink>
      <RouterLink class="btn btn-secondary" :to="{ name: 'admin-billing', query: { tab: 'reconciliation' } }">{{ t('opsUX.reconciliation') }}</RouterLink>
      <RouterLink class="btn btn-secondary" :to="{ name: 'admin-statistics' }">{{ t('nav.statistics') }}</RouterLink>
    </div>
  </div>
</template>
