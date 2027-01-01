<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref } from 'vue'
import api from '@/api'
import { billingTypes, rechargeStatuses, statusClass } from '@/utils/orderStatus'
import BillingAmount from '@/components/BillingAmount.vue'
import RechargeReceipt from '@/components/RechargeReceipt.vue'
import { useOrderQuery } from '@/composables/useOrderQuery'
import ListPagination from '@/components/ListPagination.vue'
import ManualPaymentModal from '@/components/ManualPaymentModal.vue'
import RechargeOrderActions from '@/components/RechargeOrderActions.vue'
import { useRechargePayment } from '@/composables/useRechargePayment'
import { formatDate, formatMoney as formatAmount } from '@/utils/formatters'
import { useI18n } from 'vue-i18n'
import { useReveal } from '@/composables/useReveal'
import { instanceDetailPath } from '@/utils/app-paths'

const { t, locale } = useI18n()

const revealRoot = ref<HTMLElement | null>(null)
useReveal(revealRoot)

type OrderSourceType = 'recharge' | 'instance_billing'

interface OrderItem {
  id: string
  sourceType: OrderSourceType
  sourceId: number
  orderNo: string
  title: string
  status: string
  rawStatus: string
  amount: number
  actualAmount: number | null
  fee: number
  provider: { id: number; name: string; type: string } | null
  paymentMethod: string | null
  tradeNo: string | null
  failReason: string | null
  instance: {
    id: number
    name: string
    displayName: string | null
    packagePlan?: { id: number; name: string; package?: { id: number; name: string } | null } | null
  } | null
  months: number | null
  periodStart: string | null
  periodEnd: string | null
  remark: string | null
  createdAt: string
  completedAt: string | null
  expiredAt: string | null
}

const orders = ref<OrderItem[]>([])
const selectedOrder = ref<OrderItem | null>(null)
const page = ref(1)
const pageSize = 10
const total = ref(0)
const type = ref('')
const status = ref('')
const keyword = ref('')
const fromDate = ref('')
const toDate = ref('')
const instanceQuery = ref('')
const loading = ref(false)
const detailLoading = ref(false)
const exporting = ref(false)
const listError = ref(false)
const detailError = ref(false)
const exportError = ref(false)
const invalidDates = computed(() => !!fromDate.value && !!toDate.value && fromDate.value > toDate.value)
let detailSequence = 0
let loadSequence = 0
let debounce: ReturnType<typeof setTimeout> | undefined
let disposed = false

const syncQuery = useOrderQuery({ page, type, status, createdFrom: fromDate, createdTo: toDate }, loadOrders)
let download: AbortController | undefined

const payment = useRechargePayment(async orderNo => {
  const current = selectedOrder.value
  await Promise.all([loadOrders(), current?.orderNo === orderNo ? openDetail(current) : undefined])
})

const filters = computed(() => ({
  type: type.value || undefined,
  status: status.value || undefined,
  keyword: keyword.value.trim() || undefined,
  instanceQuery: instanceQuery.value.trim() || undefined,
  createdFrom: fromDate.value ? new Date(`${fromDate.value}T00:00:00`).toISOString() : undefined,
  createdTo: toDate.value ? new Date(`${toDate.value}T23:59:59.999`).toISOString() : undefined
}))

const statusOptions = computed(() => type.value === 'instance_billing'
  ? billingTypes.map(value => ({ value, label: t(`orderCenter.${value}`) }))
  : rechargeStatuses.map(value => ({ value, label: payment.statusLabel(value) })))

const exportSummary = computed(() => [
  type.value ? sourceLabel(type.value as OrderSourceType) : t('orderCenter.allTypes'),
  statusOptions.value.find(opt => opt.value === status.value)?.label || t('orderCenter.allStatuses'),
  filters.value.createdFrom, filters.value.createdTo,
  (filters.value.keyword || filters.value.instanceQuery) && t('billingUX.privateFilter')
].filter(Boolean).join(' · '))

function formatMoney(value: number | null | undefined) {
  return value == null ? '-' : `¥${formatAmount(value, locale.value)}`
}

function formatTime(value: string | null | undefined) {
  return formatDate(value, locale.value)
}

function statusLabel(order: OrderItem) {
  return payment.statusLabel(order.sourceType === 'recharge' ? order.rawStatus : order.status)
}

function orderTitle(order: OrderItem) {
  return order.sourceType === 'instance_billing' && billingTypes.includes(order.rawStatus)
    ? t(`orderCenter.${order.rawStatus}`) : sourceLabel(order.sourceType)
}

function sourceLabel(sourceType: OrderSourceType): string {
  return sourceType === 'recharge' ? t('orderCenter.recharge') : t('orderCenter.billing')
}

function instanceName(order: OrderItem): string {
  if (!order.instance) return '-'
  return order.instance.displayName || order.instance.name
}

async function loadOrders(): Promise<void> {
  clearTimeout(debounce)
  const sequence = ++loadSequence
  loading.value = true
  listError.value = false
  exportError.value = false
  try {
    if (invalidDates.value) return
    const res = await api.orders.list({ ...filters.value, page: page.value, pageSize })
    if (sequence !== loadSequence) return
    total.value = res.total
    const lastPage = Math.max(1, Math.ceil(res.total / pageSize))
    if (page.value > lastPage) {
      page.value = lastPage
      syncQuery(true)
      await loadOrders()
      return
    }
    orders.value = res.orders
  } catch {
    if (sequence === loadSequence) listError.value = true
  } finally {
    if (sequence === loadSequence) loading.value = false
  }
}

async function exportOrders() {
  if (exporting.value || loading.value || invalidDates.value) return
  const current = new AbortController()
  download = current
  exporting.value = true
  exportError.value = false
  try {
    const csv = await api.orders.exportCsv({ ...filters.value, locale: locale.value }, current.signal)
    if (disposed || current.signal.aborted) return
    if (!csv.size) throw new Error()
    const url = URL.createObjectURL(csv)
    const link = document.createElement('a')
    link.href = url
    link.download = `orders-${new Date().toISOString().slice(0, 10)}-UTC.csv`
    link.click()
    setTimeout(() => URL.revokeObjectURL(url), 1000)
  } catch {
    if (!current.signal.aborted) exportError.value = true
  } finally {
    if (download === current) exporting.value = false
  }
}

async function openDetail(order: OrderItem) {
  const sequence = ++detailSequence
  selectedOrder.value = order
  detailLoading.value = true
  detailError.value = false
  try {
    const res = await api.orders.detail(order.sourceType, order.sourceId)
    if (sequence === detailSequence) selectedOrder.value = res.order
  } catch {
    if (sequence === detailSequence) detailError.value = true
  } finally {
    if (sequence === detailSequence) detailLoading.value = false
  }
}

function closeDetail() {
  detailSequence++
  selectedOrder.value = null
}

function applyFilters(delay = 0) {
  clearTimeout(debounce)
  ++loadSequence
  page.value = 1
  syncQuery()
  loading.value = true
  if (delay) debounce = setTimeout(loadOrders, delay)
  else void loadOrders()
}

function clearFilters() {
  type.value = ''
  status.value = ''
  keyword.value = ''
  fromDate.value = ''
  toDate.value = ''
  instanceQuery.value = ''
  applyFilters()
}

function goPage(nextPage: number) {
  if (loading.value || nextPage < 1 || nextPage > Math.ceil(total.value / pageSize)) return
  page.value = nextPage
  syncQuery()
  void loadOrders()
}

onMounted(() => {
  syncQuery(true)
  void loadOrders()
  void payment.resume()
})
onUnmounted(() => {
  disposed = true
  download?.abort()
  clearTimeout(debounce)
  loadSequence++
  detailSequence++
})
</script>

<template>
  <div ref="revealRoot" class="orders-page min-w-0 space-y-5 animate-fade-in">
    <header data-reveal class="page-header flex-col sm:flex-row">
      <div>
        <h1 class="page-title">{{ t('orderCenter.title') }}</h1>
        <p class="page-description">{{ t('orderCenter.description') }}</p>
      </div>
      <button class="btn btn-secondary w-full justify-center gap-2 sm:w-auto" :disabled="loading" @click="loadOrders">
        <svg class="h-4 w-4" :class="{ 'animate-spin': loading }" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
          <path d="M21 12a9 9 0 1 1-2.64-6.36" />
          <polyline points="21 3 21 9 15 9" />
        </svg>
        {{ t('common.refresh') }}
      </button>
    </header>

    <RechargeReceipt :payment="payment" />
    <form data-reveal class="card space-y-4 p-4 sm:p-5" @submit.prevent="applyFilters()">
      <div class="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3">
        <label class="min-w-0 text-sm font-medium">{{ t('orderCenter.keyword') }}<input v-model="keyword" type="search" maxlength="128" class="input mt-2 w-full font-normal" @input="applyFilters(300)" /></label>
        <label class="min-w-0 text-sm font-medium">{{ t('operations.instanceSearch') }}<input v-model="instanceQuery" type="search" maxlength="128" class="input mt-2 w-full font-normal" @input="applyFilters(300)" /></label>
        <label class="min-w-0 text-sm font-medium">{{ t('wallet.type') }}
          <select v-model="type" class="input mt-2 w-full font-normal" @change="status = ''; applyFilters()">
            <option value="">{{ t('orderCenter.allTypes') }}</option>
            <option value="recharge">{{ t('orderCenter.recharge') }}</option>
            <option value="instance_billing">{{ t('orderCenter.billing') }}</option>
          </select>
        </label>
        <label class="min-w-0 text-sm font-medium">{{ t('operations.from') }}<input v-model="fromDate" type="date" class="input mt-2 w-full font-normal" :aria-invalid="invalidDates" @change="applyFilters()" /></label>
        <label class="min-w-0 text-sm font-medium">{{ t('operations.to') }}<input v-model="toDate" type="date" class="input mt-2 w-full font-normal" :aria-invalid="invalidDates" @change="applyFilters()" /></label>
        <label class="min-w-0 text-sm font-medium">{{ t('common.status') }}
          <select v-model="status" class="input mt-2 w-full font-normal" @change="applyFilters()">
            <option value="">{{ t('orderCenter.allStatuses') }}</option>
            <option v-for="item in statusOptions" :key="item.value" :value="item.value">{{ item.label }}</option>
          </select>
        </label>
      </div>
      <div class="flex flex-wrap items-center gap-2">
        <button class="btn btn-primary" :disabled="invalidDates || loading">{{ t('common.search') }}</button>
        <button type="button" class="btn btn-secondary" @click="clearFilters">{{ t('common.reset') }}</button>
        <button v-if="exporting" type="button" class="btn btn-secondary" @click="download?.abort()">{{ t('common.cancel') }}</button>
        <button type="button" class="btn btn-secondary sm:ml-auto" :disabled="exporting || loading || listError || invalidDates || !total" @click="exportOrders">
          {{ exporting ? t('orderCenter.exporting') : t('operations.export') }}
        </button>
      </div>
      <p v-if="!invalidDates && !listError && !loading" role="status" class="text-sm text-themed-muted [overflow-wrap:anywhere]">
        {{ t('billingUX.exportScope', { count: total }) }} {{ exportSummary }}
      </p>
      <p v-if="invalidDates" role="alert" class="text-sm text-[var(--destructive)]">{{ t('orderCenter.badDates') }}</p>
      <p v-if="exportError" role="alert" class="text-sm text-[var(--destructive)]">{{ t('orderCenter.exportFailed') }}</p>
    </form>

    <section v-show="!invalidDates" data-reveal class="card min-w-0 overflow-hidden">
      <div v-if="loading" role="status" class="p-10 text-center text-sm text-themed-muted">{{ t('common.loading') }}</div>
      <div v-else-if="listError" role="alert" class="flex flex-wrap items-center justify-center gap-3 p-6">
        {{ t('orderCenter.loadFailed') }}
        <button class="btn btn-secondary" @click="loadOrders">{{ t('common.retry') }}</button>
      </div>
      <div v-else-if="orders.length === 0" class="flex flex-col items-center gap-3 px-6 py-14 text-center">
        <div class="flex h-14 w-14 items-center justify-center rounded-lg border border-themed bg-themed-secondary text-themed-muted">
          <svg class="h-7 w-7" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
            <path d="M5 4h11l3 3v13H5z" />
            <path d="M9 12h6M9 16h6M9 8h3" />
          </svg>
        </div>
        <div class="text-sm text-themed-muted">{{ t('orderCenter.empty') }}</div>
      </div>
      <div v-else class="space-y-3 p-4 lg:hidden">
        <div
          v-for="order in orders"
          :key="order.id"
          class="rounded-lg border border-themed bg-themed-surface p-4 shadow-sm"
        >
          <div class="flex items-start justify-between gap-3">
            <div class="min-w-0">
              <div class="truncate text-sm font-semibold text-themed" :title="orderTitle(order)">{{ orderTitle(order) }}</div>
              <div class="mt-1 font-mono text-xs text-themed-muted" :title="order.orderNo">{{ order.orderNo }}</div>
            </div>
            <span :class="['inline-flex shrink-0 rounded-lg border px-2 py-0.5 text-xs font-medium', statusClass(order.status)]">
              {{ statusLabel(order) }}
            </span>
          </div>

          <div class="mt-4 grid grid-cols-1 gap-2 text-sm min-[400px]:grid-cols-2">
            <div class="rounded-lg bg-themed-secondary px-3 py-2">
              <div class="text-xs font-medium text-themed-muted">{{ t('wallet.type') }}</div>
              <div class="mt-1 text-themed">{{ sourceLabel(order.sourceType) }}</div>
            </div>
            <div class="rounded-lg bg-themed-secondary px-3 py-2">
              <div class="text-xs font-medium text-themed-muted">{{ t('wallet.amount') }}</div>
              <div class="mt-1 font-mono font-semibold tabular-nums text-themed"><BillingAmount :amount="order.amount" :type="order.rawStatus" /></div>
            </div>
            <div class="rounded-lg bg-themed-secondary px-3 py-2">
              <div class="text-xs font-medium text-themed-muted">{{ t('operations.instance') }}</div>
              <div class="mt-1 text-themed" :title="instanceName(order)">{{ instanceName(order) }}</div>
            </div>
            <div class="rounded-lg bg-themed-secondary px-3 py-2">
              <div class="text-xs font-medium text-themed-muted">{{ t('wallet.time') }}</div>
              <div class="mt-1 text-xs text-themed">{{ formatTime(order.createdAt) }}</div>
            </div>
          </div>

          <div class="mt-4 flex justify-end">
            <button class="btn btn-secondary w-full sm:w-auto" @click="openDetail(order)">{{ t('common.details') }}</button>
          </div>
        </div>
      </div>
      <div v-if="!loading && !listError && orders.length > 0" class="hidden overflow-hidden lg:block">
        <table class="w-full table-fixed divide-y divide-themed">
          <thead class="bg-themed-tertiary">
            <tr class="text-left text-xs font-semibold text-themed-muted">
              <th class="w-[20%] px-4 py-3">{{ t('orderCenter.order') }}</th>
              <th class="w-[12%] px-4 py-3">{{ t('wallet.type') }}</th>
              <th class="w-[13%] px-4 py-3">{{ t('wallet.amount') }}</th>
              <th class="w-[13%] px-4 py-3">{{ t('common.status') }}</th>
              <th class="w-[15%] px-4 py-3">{{ t('operations.instance') }}</th>
              <th class="w-[16%] px-4 py-3">{{ t('wallet.time') }}</th>
              <th class="w-[11%] px-4 py-3 text-right">{{ t('common.actions') }}</th>
            </tr>
          </thead>
          <tbody class="divide-y divide-themed">
            <tr v-for="order in orders" :key="order.id" class="text-sm transition-colors hover:bg-themed-hover">
              <td class="px-4 py-3">
                <div class="truncate font-medium text-themed" :title="orderTitle(order)">{{ orderTitle(order) }}</div>
                <div class="truncate font-mono text-xs text-themed-muted" :title="order.orderNo">{{ order.orderNo }}</div>
              </td>
              <td class="px-4 py-3 text-themed-muted">
                <div class="break-words">{{ sourceLabel(order.sourceType) }}</div>
              </td>
              <td class="px-4 py-3 font-mono font-medium tabular-nums text-themed break-words"><BillingAmount :amount="order.amount" :type="order.rawStatus" /></td>
              <td class="px-4 py-3">
                <span :class="['inline-flex max-w-full rounded-lg border px-2 py-0.5 text-xs font-medium', statusClass(order.status)]">{{ statusLabel(order) }}</span>
              </td>
              <td class="px-4 py-3 text-themed-muted">
                <div class="truncate" :title="instanceName(order)">{{ instanceName(order) }}</div>
              </td>
              <td class="px-4 py-3 text-themed-muted break-words">{{ formatTime(order.createdAt) }}</td>
              <td class="px-2 py-3 text-right break-words">
                <button class="btn btn-sm btn-secondary max-w-full whitespace-normal" @click="openDetail(order)">{{ t('common.details') }}</button>
              </td>
            </tr>
          </tbody>
        </table>
      </div>

      <ListPagination v-if="!listError" class="border-t border-themed px-4" :page="page" :total="total"
        :page-size="pageSize" :disabled="loading" @change="goPage" />
    </section>

    <div v-if="selectedOrder" class="fixed inset-0 z-50 flex justify-end bg-black/40 backdrop-blur-sm" @click.self="closeDetail">
      <aside v-dialog-focus role="dialog" aria-modal="true" aria-labelledby="order-detail-title" @keydown.esc.stop="closeDetail"
        class="flex h-full w-full max-w-xl flex-col overflow-y-auto overscroll-contain border-l border-themed bg-themed-surface shadow-xl">
        <div class="flex items-start justify-between gap-3 border-b border-themed bg-themed p-4 sm:p-6">
          <div class="min-w-0">
            <h2 id="order-detail-title" class="text-xl font-semibold text-themed">{{ orderTitle(selectedOrder) }}</h2>
            <p class="mt-1 font-mono text-sm text-themed-muted">{{ selectedOrder.orderNo }}</p>
          </div>
          <button class="btn btn-sm btn-secondary shrink-0" @click="closeDetail">
            <svg class="h-4 w-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
              <line x1="18" y1="6" x2="6" y2="18" />
              <line x1="6" y1="6" x2="18" y2="18" />
            </svg>
            {{ t('common.close') }}
          </button>
        </div>

        <div v-if="detailLoading" role="status" class="p-6 text-sm text-themed-muted">{{ t('common.loading') }}</div>
        <div v-else-if="detailError" role="alert" class="flex flex-wrap items-center gap-3 p-6">
          {{ t('orderCenter.detailFailed') }}
          <button class="btn btn-secondary" @click="openDetail(selectedOrder)">{{ t('common.retry') }}</button>
        </div>
        <template v-else>
          <RechargeReceipt v-if="payment.receipt?.orderNo === selectedOrder.orderNo" :payment="payment" />
          <RechargeOrderActions v-if="selectedOrder.sourceType === 'recharge'" class="p-4"
            :payment="payment" :order-no="selectedOrder.orderNo" :status="selectedOrder.rawStatus"
            :expired-at="selectedOrder.expiredAt" :provider-name="selectedOrder.provider?.name" />
          <dl class="grid grid-cols-1 gap-px bg-themed-secondary p-px text-sm">
            <div class="grid grid-cols-1 gap-1 bg-themed-surface px-4 py-3 sm:grid-cols-3 sm:gap-3 sm:px-6"><dt class="text-themed-muted">{{ t('common.status') }}</dt><dd class="min-w-0 sm:col-span-2 text-themed"><span :class="['inline-flex rounded-lg border px-2 py-0.5 text-xs font-medium', statusClass(selectedOrder.status)]">{{ statusLabel(selectedOrder) }}</span></dd></div>
            <div class="grid grid-cols-1 gap-1 bg-themed-surface px-4 py-3 sm:grid-cols-3 sm:gap-3 sm:px-6"><dt class="text-themed-muted">{{ t('wallet.amount') }}</dt><dd class="min-w-0 sm:col-span-2 font-mono tabular-nums text-themed"><BillingAmount :amount="selectedOrder.amount" :type="selectedOrder.rawStatus" /></dd></div>
            <div class="grid grid-cols-1 gap-1 bg-themed-surface px-4 py-3 sm:grid-cols-3 sm:gap-3 sm:px-6"><dt class="text-themed-muted">{{ selectedOrder.status === 'pending' ? t('wallet.estimatedAmount') : t('wallet.actualAmount') }}</dt><dd class="min-w-0 sm:col-span-2 font-mono tabular-nums text-themed">{{ selectedOrder.actualAmount === null ? '-' : formatMoney(selectedOrder.actualAmount) }}</dd></div>
            <div class="grid grid-cols-1 gap-1 bg-themed-surface px-4 py-3 sm:grid-cols-3 sm:gap-3 sm:px-6"><dt class="text-themed-muted">{{ t('wallet.feeNote') }}</dt><dd class="min-w-0 sm:col-span-2 font-mono tabular-nums text-themed">{{ formatMoney(selectedOrder.fee) }}</dd></div>
            <div class="grid grid-cols-1 gap-1 bg-themed-surface px-4 py-3 sm:grid-cols-3 sm:gap-3 sm:px-6"><dt class="text-themed-muted">{{ t('wallet.paymentChannel') }}</dt><dd class="min-w-0 sm:col-span-2 text-themed">{{ selectedOrder.provider?.name || (selectedOrder.paymentMethod === 'balance' ? t('wallet.currentBalance') : selectedOrder.paymentMethod) || '-' }}</dd></div>
            <div class="grid grid-cols-1 gap-1 bg-themed-surface px-4 py-3 sm:grid-cols-3 sm:gap-3 sm:px-6"><dt class="text-themed-muted">{{ t('orderCenter.tradeNo') }}</dt><dd class="min-w-0 sm:col-span-2 break-all font-mono text-themed">{{ selectedOrder.tradeNo || '-' }}</dd></div>
            <div class="grid grid-cols-1 gap-1 bg-themed-surface px-4 py-3 sm:grid-cols-3 sm:gap-3 sm:px-6"><dt class="text-themed-muted">{{ t('operations.instance') }}</dt><dd class="min-w-0 sm:col-span-2 text-themed"><RouterLink v-if="selectedOrder.instance" class="underline break-words" :to="instanceDetailPath(selectedOrder.instance.id)">{{ instanceName(selectedOrder) }}</RouterLink><span v-else>-</span></dd></div>
            <div class="grid grid-cols-1 gap-1 bg-themed-surface px-4 py-3 sm:grid-cols-3 sm:gap-3 sm:px-6"><dt class="text-themed-muted">{{ t('orderCenter.period') }}</dt><dd class="min-w-0 sm:col-span-2 text-themed">{{ selectedOrder.months ? t('orderCenter.months', { months: selectedOrder.months }) : '-' }}</dd></div>
            <div class="grid grid-cols-1 gap-1 bg-themed-surface px-4 py-3 sm:grid-cols-3 sm:gap-3 sm:px-6"><dt class="text-themed-muted">{{ t('orderCenter.start') }}</dt><dd class="min-w-0 sm:col-span-2 text-themed">{{ formatTime(selectedOrder.periodStart) }}</dd></div>
            <div class="grid grid-cols-1 gap-1 bg-themed-surface px-4 py-3 sm:grid-cols-3 sm:gap-3 sm:px-6"><dt class="text-themed-muted">{{ t('orderCenter.end') }}</dt><dd class="min-w-0 sm:col-span-2 text-themed">{{ formatTime(selectedOrder.periodEnd) }}</dd></div>
            <div class="grid grid-cols-1 gap-1 bg-themed-surface px-4 py-3 sm:grid-cols-3 sm:gap-3 sm:px-6"><dt class="text-themed-muted">{{ t('common.createdAt') }}</dt><dd class="min-w-0 sm:col-span-2 text-themed">{{ formatTime(selectedOrder.createdAt) }}</dd></div>
            <div class="grid grid-cols-1 gap-1 bg-themed-surface px-4 py-3 sm:grid-cols-3 sm:gap-3 sm:px-6"><dt class="text-themed-muted">{{ t('wallet.completedAt') }}</dt><dd class="min-w-0 sm:col-span-2 text-themed">{{ formatTime(selectedOrder.completedAt) }}</dd></div>
            <div class="grid grid-cols-1 gap-1 bg-themed-surface px-4 py-3 sm:grid-cols-3 sm:gap-3 sm:px-6"><dt class="text-themed-muted">{{ t('orderCenter.failure') }}</dt><dd class="min-w-0 sm:col-span-2 text-themed">{{ selectedOrder.failReason || '-' }}</dd></div>
            <div class="grid grid-cols-1 gap-1 bg-themed-surface px-4 py-3 sm:grid-cols-3 sm:gap-3 sm:px-6"><dt class="text-themed-muted">{{ t('orderCenter.remark') }}</dt><dd class="min-w-0 sm:col-span-2 text-themed">{{ selectedOrder.remark || '-' }}</dd></div>
          </dl>
        </template>
      </aside>
    </div>
    <ManualPaymentModal :payment="payment" />
  </div>
</template>

<style scoped>
.orders-page {
  overflow-wrap: anywhere;
}

.orders-page table :is(th, td) {
  padding: 0.5rem;
}

.orders-page table .btn-sm {
  padding-inline: 0.375rem;
}
</style>
