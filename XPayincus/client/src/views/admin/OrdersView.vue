<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { useRoute } from 'vue-router'
import api from '@/api/admin'
import { useI18n } from 'vue-i18n'
import { billingTypes, rechargeStatuses, statusClass, orderStatusLabel } from '@/utils/orderStatus'
import BillingAmount from '@/components/BillingAmount.vue'
import { useOrderQuery } from '@/composables/useOrderQuery'
import { useBillingReview } from '@/stores/billingReview'
import ListPagination from '@/components/ListPagination.vue'
import { formatDate, formatMoney as formatAmount } from '@/utils/formatters'

type OrderSourceType = 'recharge' | 'instance_billing'
type OrderOperationStatus = 'pending_review' | 'confirmed' | 'compensated' | 'closed'

const route = useRoute()
const { t, locale } = useI18n()

interface OrderOperationCase {
  id: number
  sourceType: OrderSourceType
  sourceId: number
  orderNo: string | null
  userId: number
  status: OrderOperationStatus
  reason: string
  result: string | null
  refundAmount: number | null
  providerSummary: Record<string, any> | null
  createdBy: { id: number; username: string } | null
  updatedBy: { id: number; username: string } | null
  balanceAdjustmentRequestId: number | null
  balanceAdjustmentRequest: BalanceAdjustmentRequest | null
  createdAt: string
  updatedAt: string
}

interface AdminOrderItem {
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
  userId: number
  user: { id: number; username: string; email: string } | null
  provider: { id: number; name: string; type: string } | null
  providerStatusSummary: {
    provider: { id: number; name: string; type: string } | null
    rawStatus: string
    paymentMethod: string | null
    tradeNo: string | null
    callbackAt: string | null
  } | null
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
  operationCase: OrderOperationCase | null
}

interface BalanceAdjustmentRequest {
  id: number
  userId: number
  user: { id: number; username: string; email: string | null }
  requestedBy: { id: number; username: string }
  reviewedBy: { id: number; username: string } | null
  amount: number
  requestType: string
  status: string
  sourceType: string | null
  sourceId: number | null
  orderNo: string | null
  reason: string
  reviewRemark: string | null
  balanceLogId: number | null
  balanceLog: {
    id: number
    type: string
    amount: number
    balanceBefore: number
    balanceAfter: number
  } | null
  createdAt: string
  updatedAt: string
  reviewedAt: string | null
}

const orders = ref<AdminOrderItem[]>([])
const selectedOrder = ref<AdminOrderItem | null>(null)
const adjustmentRequests = ref<BalanceAdjustmentRequest[]>([])
const loading = ref(false)
const requestLoading = ref(false)
const detailLoading = ref(false)
const detailError = ref(false)
let detailSequence = 0
let orderSequence = 0
let requestSequence = 0
const error = ref('')
const requestError = ref('')
const page = ref(1)
const pageSize = ref(10)
const total = ref(0)
const requestPage = ref(1)
const requestPageSize = 7
const requestTotal = ref(0)
const requestStatus = ref('pending')
const type = ref('')
const status = ref('')
const userId = ref('')
const keyword = ref('')
const createdFrom = ref('')
const createdTo = ref('')
const actionLoading = ref(false)
const reviewLoadingId = ref<number | null>(null)
const actionMessage = ref('')
const actionError = ref('')
const completeTradeNo = ref('')
const completeActualAmount = ref('')
const failReason = ref('')
const adjustmentAmount = ref('')
const adjustmentRemark = ref('')
const operationStatus = ref<OrderOperationStatus>('pending_review')
const operationReason = ref('')
const operationResult = ref('')
const operationRefundAmount = ref('')
const operationCreateRefundRequest = ref(false)

const review = useBillingReview()
const syncQuery = useOrderQuery({ page, type, status, createdFrom, createdTo, requestStatus, requestPage }, () => {
  void loadOrders()
  void loadAdjustmentRequests()
})
const totalPages = computed(() => Math.max(1, Math.ceil(total.value / pageSize.value)))
const requestTotalPages = computed(() => Math.max(1, Math.ceil(requestTotal.value / requestPageSize)))

const typeOptions = computed(() => [
  { value: '', label: t('orderCenter.allTypes') },
  { value: 'recharge', label: t('orderCenter.recharge') },
  { value: 'instance_billing', label: t('orderCenter.billing') }
])

const statusOptions = computed(() => [
  { value: '', label: t('orderCenter.allStatuses') },
  ...(type.value === 'instance_billing'
    ? billingTypes.map(value => ({ value, label: t(`orderCenter.${value}`) }))
    : rechargeStatuses.map(value => ({ value, label: orderStatusLabel(value, t) })))
])

const requestStatusOptions = computed(() => [
  { value: 'pending', label: t('adminOrders.pending') },
  { value: 'approved', label: t('adminOrders.approved') },
  { value: 'rejected', label: t('adminOrders.rejected') },
  { value: '', label: t('common.all') }
])

const operationStatusOptions = computed(() => [
  { value: 'pending_review', label: t('adminOrders.pendingReview') },
  { value: 'confirmed', label: t('adminOrders.confirmed') },
  { value: 'compensated', label: t('adminOrders.compensated') },
  { value: 'closed', label: t('adminOrders.closed') }
])

function formatMoney(value: number | null | undefined): string {
  return value == null ? '-' : `¥${formatAmount(value, locale.value)}`
}

function formatTime(value: string | null | undefined): string {
  return formatDate(value, locale.value)
}

function statusLabel(order: AdminOrderItem): string {
  const statusValue = order.sourceType === 'recharge' ? order.rawStatus : order.status
  return orderStatusLabel(statusValue, t)
}

function orderTitle(order: AdminOrderItem) {
  return order.sourceType === 'instance_billing' && billingTypes.includes(order.rawStatus)
    ? t(`orderCenter.${order.rawStatus}`) : sourceLabel(order.sourceType)
}

function balanceChange(request: BalanceAdjustmentRequest) {
  if (request.balanceLog) return request.balanceLog.amount
  // Approval reclaims the credited balance for recharge refunds.
  return request.requestType === 'refund' && request.sourceType === 'recharge'
    ? -Math.abs(request.amount) : request.amount
}

function operationStatusLabel(statusValue: string | null | undefined): string {
  if (!statusValue) return t('adminOrders.notRegistered')
  return operationStatusOptions.value.find(item => item.value === statusValue)?.label ?? statusValue
}

function operationStatusClass(statusValue: string | null | undefined): string {
  if (statusValue === 'pending_review') return 'bg-yellow-50 text-yellow-700 border-yellow-200 dark:bg-yellow-900/30 dark:text-yellow-300 dark:border-yellow-800'
  if (statusValue === 'confirmed') return 'bg-blue-50 text-blue-700 border-blue-200 dark:bg-blue-500/10 dark:text-blue-300 dark:border-blue-500/20'
  if (statusValue === 'compensated') return 'bg-green-50 text-green-700 border-green-200 dark:bg-green-900/30 dark:text-green-300 dark:border-green-800'
  if (statusValue === 'closed') return 'bg-gray-100 text-gray-700 border-gray-200 dark:bg-gray-800 dark:text-gray-300 dark:border-gray-700'
  return 'bg-gray-100 text-gray-700 border-gray-200 dark:bg-gray-800 dark:text-gray-300 dark:border-gray-700'
}

function sourceLabel(sourceType: string | null): string {
  if (sourceType === 'recharge') return t('orderCenter.recharge')
  if (sourceType === 'instance_billing') return t('orderCenter.billing')
  return sourceType || '-'
}

function adjustmentTypeLabel(requestType: string): string {
  return requestType === 'refund' ? t('adminOrders.refundRequest') : t('adminOrders.manualRequest')
}

function adjustmentStatusLabel(statusValue: string): string {
  return requestStatusOptions.value.find(item => item.value === statusValue)?.label ?? statusValue
}

function adjustmentStatusClass(statusValue: string): string {
  if (statusValue === 'approved') return 'bg-green-50 text-green-700 border-green-200 dark:bg-green-900/30 dark:text-green-300 dark:border-green-800'
  if (statusValue === 'pending') return 'bg-yellow-50 text-yellow-700 border-yellow-200 dark:bg-yellow-900/30 dark:text-yellow-300 dark:border-yellow-800'
  if (statusValue === 'rejected') return 'bg-rose-50 text-rose-700 border-rose-200 dark:bg-rose-500/10 dark:text-rose-300 dark:border-rose-500/20'
  return 'bg-gray-100 text-gray-700 border-gray-200 dark:bg-gray-800 dark:text-gray-300 dark:border-gray-700'
}

const canCompleteRecharge = computed(() => {
  return selectedOrder.value?.sourceType === 'recharge' && ['pending', 'paid'].includes(selectedOrder.value.rawStatus)
})

const canFailRecharge = computed(() => {
  return selectedOrder.value?.sourceType === 'recharge' && ['pending', 'paid'].includes(selectedOrder.value.rawStatus)
})

const canAdjustBalance = computed(() => {
  return Boolean(selectedOrder.value?.userId)
})

function instanceName(order: AdminOrderItem): string {
  if (!order.instance) return '-'
  return order.instance.displayName || order.instance.name
}

function parsedUserId(): number | undefined {
  const trimmed = userId.value.trim()
  if (!/^[1-9]\d*$/.test(trimmed)) return undefined
  const id = Number(trimmed)
  return Number.isSafeInteger(id) && id <= 2147483647 ? id : undefined
}

function syncOperationForm(order: AdminOrderItem) {
  const operationCase = order.operationCase
  operationStatus.value = operationCase?.status || 'pending_review'
  operationReason.value = operationCase?.reason || t('adminOrders.pendingNote', {
    source: sourceLabel(order.sourceType), order: order.orderNo
  })
  operationResult.value = operationCase?.result || ''
  operationRefundAmount.value = operationCase?.refundAmount ? String(operationCase.refundAmount) : ''
  operationCreateRefundRequest.value = false
}

const hasPendingRefundRequest = computed(() => {
  const request = selectedOrder.value?.operationCase?.balanceAdjustmentRequest
  return request?.requestType === 'refund' && request.status === 'pending'
})

async function loadOrders(): Promise<void> {
  const sequence = ++orderSequence
  loading.value = true
  error.value = ''
  try {
    if (userId.value.trim() && !parsedUserId()) {
      error.value = t('adminOrders.invalidUser')
      return
    }
    if (createdFrom.value && createdTo.value && createdFrom.value > createdTo.value) {
      error.value = t('orderCenter.badDates')
      return
    }
    const res = await api.orders.list({
      page: page.value,
      pageSize: pageSize.value,
      type: type.value || undefined,
      status: status.value || undefined,
      userId: parsedUserId(),
      keyword: keyword.value.trim() || undefined,
      createdFrom: createdFrom.value ? new Date(`${createdFrom.value}T00:00:00`).toISOString() : undefined,
      createdTo: createdTo.value ? new Date(`${createdTo.value}T23:59:59.999`).toISOString() : undefined
    })
    if (sequence !== orderSequence) return
    orders.value = res.orders as AdminOrderItem[]
    total.value = res.total
    if (page.value > totalPages.value) {
      page.value = totalPages.value
      syncQuery(true)
      await loadOrders()
    }
  } catch (err: any) {
    if (sequence === orderSequence) error.value = err?.message || t('orderCenter.loadFailed')
  } finally {
    if (sequence === orderSequence) loading.value = false
  }
}

async function loadAdjustmentRequests(): Promise<void> {
  const sequence = ++requestSequence
  requestLoading.value = true
  requestError.value = ''
  try {
    const res = await api.admin.getBalanceAdjustmentRequests({
      page: requestPage.value,
      pageSize: requestPageSize,
      status: requestStatus.value || undefined
    })
    if (sequence !== requestSequence) return
    adjustmentRequests.value = res.requests as BalanceAdjustmentRequest[]
    requestTotal.value = res.total
    if (requestPage.value > requestTotalPages.value) {
      requestPage.value = requestTotalPages.value
      syncQuery(true)
      await loadAdjustmentRequests()
    }
  } catch (err: any) {
    if (sequence === requestSequence) requestError.value = err?.message || t('adminOrders.approvalError')
  } finally {
    if (sequence === requestSequence) requestLoading.value = false
  }
}

async function openDetail(order: AdminOrderItem, loaded = false) {
  const sequence = ++detailSequence
  detailError.value = false
  selectedOrder.value = order
  actionMessage.value = ''
  actionError.value = ''
  completeTradeNo.value = order.tradeNo || ''
  completeActualAmount.value = order.actualAmount ? String(order.actualAmount) : ''
  failReason.value = order.failReason || ''
  adjustmentAmount.value = ''
  adjustmentRemark.value = t('adminOrders.manualNote', {
    source: sourceLabel(order.sourceType), order: order.orderNo
  })
  syncOperationForm(order)
  if (loaded) {
    detailLoading.value = false
    return
  }
  detailLoading.value = true
  try {
    const res = await api.orders.detail(order.sourceType, order.sourceId)
    if (sequence !== detailSequence) return
    selectedOrder.value = res.order as AdminOrderItem
    completeTradeNo.value = selectedOrder.value.tradeNo || ''
    completeActualAmount.value = selectedOrder.value.actualAmount ? String(selectedOrder.value.actualAmount) : ''
    syncOperationForm(selectedOrder.value)
  } catch {
    if (sequence === detailSequence) detailError.value = true
  } finally {
    if (sequence === detailSequence) detailLoading.value = false
  }
}

function closeDetail() {
  if (actionLoading.value) return
  detailSequence++
  selectedOrder.value = null
}

function parseActionAmount(value: string): number | null {
  const trimmed = value.trim()
  if (!trimmed) return null
  if (!/^-?\d+(\.\d{1,2})?$/.test(trimmed)) return null
  const parsed = Number(trimmed)
  return Number.isFinite(parsed) && parsed !== 0 ? parsed : null
}

function parseOptionalPositiveAmount(value: string): number | undefined | null {
  const trimmed = value.trim()
  if (!trimmed) return undefined
  if (!/^\d+(\.\d{1,2})?$/.test(trimmed)) return null
  const parsed = Number(trimmed)
  return Number.isFinite(parsed) && parsed > 0 ? parsed : null
}

async function refreshSelectedOrder() {
  if (!selectedOrder.value) return
  const current = selectedOrder.value
  try {
    const res = await api.orders.detail(current.sourceType, current.sourceId)
    selectedOrder.value = res.order as AdminOrderItem
  } catch {
    detailError.value = true
  }
  await loadOrders()
}

async function completeRecharge() {
  if (!selectedOrder.value || !canCompleteRecharge.value) return
  const actualAmount = parseOptionalPositiveAmount(completeActualAmount.value)
  if (actualAmount === null) {
    actionError.value = t('adminOrders.amountInvalid')
    return
  }

  actionLoading.value = true
  actionMessage.value = ''
  actionError.value = ''
  try {
    await api.admin.completeRechargeOrder(
      selectedOrder.value.orderNo,
      completeTradeNo.value.trim() || undefined,
      actualAmount
    )
    actionMessage.value = t('adminOrders.completeSuccess')
    await refreshSelectedOrder()
  } catch (err: any) {
    actionError.value = err?.message || t('adminOrders.completeError')
  } finally {
    actionLoading.value = false
  }
}

async function failRecharge() {
  if (!selectedOrder.value || !canFailRecharge.value) return
  const reason = failReason.value.trim()
  if (!reason) {
    actionError.value = t('adminOrders.failureRequired')
    return
  }

  actionLoading.value = true
  actionMessage.value = ''
  actionError.value = ''
  try {
    await api.admin.failRechargeOrder(selectedOrder.value.orderNo, reason)
    actionMessage.value = t('adminOrders.markFailedSuccess')
    await refreshSelectedOrder()
  } catch (err: any) {
    actionError.value = err?.message || t('adminOrders.markFailedError')
  } finally {
    actionLoading.value = false
  }
}

async function adjustBalance() {
  if (!selectedOrder.value || !canAdjustBalance.value) return
  const amount = parseActionAmount(adjustmentAmount.value)
  const remark = adjustmentRemark.value.trim()
  if (amount === null) {
    actionError.value = t('adminOrders.adjustmentInvalid')
    return
  }
  if (!remark) {
    actionError.value = t('adminOrders.adjustmentRequired')
    return
  }

  actionLoading.value = true
  actionMessage.value = ''
  actionError.value = ''
  try {
    const result = await api.admin.createBalanceAdjustmentRequest(selectedOrder.value.userId, {
      amount,
      reason: remark,
      requestType: amount > 0 ? 'refund' : 'manual_adjust',
      sourceType: selectedOrder.value.sourceType,
      sourceId: selectedOrder.value.sourceId,
      orderNo: selectedOrder.value.orderNo
    })
    actionMessage.value = t('adminOrders.adjustmentSubmitted', { id: result.request.id })
    adjustmentAmount.value = ''
    requestStatus.value = 'pending'
    requestPage.value = 1
    await loadAdjustmentRequests()
    await refreshSelectedOrder()
  } catch (err: any) {
    actionError.value = err?.message || t('adminOrders.adjustmentError')
  } finally {
    actionLoading.value = false
  }
}

async function saveOperationCase() {
  if (!selectedOrder.value || actionLoading.value) return
  const reason = operationReason.value.trim()
  const result = operationResult.value.trim()
  if (!reason) {
    actionError.value = t('adminOrders.reasonRequired')
    return
  }
  const refundAmount = operationCreateRefundRequest.value
    ? parseOptionalPositiveAmount(operationRefundAmount.value)
    : selectedOrder.value.operationCase?.refundAmount ?? undefined
  if (operationCreateRefundRequest.value && refundAmount === undefined) {
    actionError.value = t('adminOrders.refundRequired')
    return
  }
  if (refundAmount === null) {
    actionError.value = t('adminOrders.refundInvalid')
    return
  }
  if (operationCreateRefundRequest.value && hasPendingRefundRequest.value) {
    actionError.value = t('adminOrders.pendingRefund')
    return
  }

  actionLoading.value = true
  actionMessage.value = ''
  actionError.value = ''
  try {
    const response = await api.orders.recordOperation(selectedOrder.value.sourceType, selectedOrder.value.sourceId, {
      status: operationStatus.value,
      reason,
      result: result || undefined,
      refundAmount,
      createRefundRequest: operationCreateRefundRequest.value
    })
    actionMessage.value = response.adjustmentRequest
      ? t('adminOrders.adjustmentSubmitted', { id: response.adjustmentRequest.id })
      : t('adminOrders.caseSaved')
    operationCreateRefundRequest.value = false
    requestStatus.value = 'pending'
    requestPage.value = 1
    await loadAdjustmentRequests()
    await refreshSelectedOrder()
  } catch (err: any) {
    actionError.value = err?.message || t('adminOrders.caseSaveError')
  } finally {
    actionLoading.value = false
  }
}

async function approveAdjustmentRequest(request: BalanceAdjustmentRequest) {
  if (request.status !== 'pending' || reviewLoadingId.value !== null) return
  reviewLoadingId.value = request.id
  requestError.value = ''
  try {
    await api.admin.approveBalanceAdjustmentRequest(request.id, t('adminOrders.approvedNote', { id: request.id }))
    await loadAdjustmentRequests()
    await loadOrders()
  } catch (err: any) {
    requestError.value = err?.message || t('adminOrders.approvalFailed')
  } finally {
    reviewLoadingId.value = null
  }
}

async function rejectAdjustmentRequest(request: BalanceAdjustmentRequest) {
  if (request.status !== 'pending' || reviewLoadingId.value !== null) return
  reviewLoadingId.value = request.id
  requestError.value = ''
  try {
    await api.admin.rejectBalanceAdjustmentRequest(request.id, t('adminOrders.rejectedNote', { id: request.id }))
    await loadAdjustmentRequests()
  } catch (err: any) {
    requestError.value = err?.message || t('adminOrders.rejectFailed')
  } finally {
    reviewLoadingId.value = null
  }
}

function applyFilters() {
  page.value = 1
  syncQuery()
  void loadOrders()
}

function clearFilters() {
  type.value = ''
  status.value = ''
  userId.value = ''
  keyword.value = ''
  createdFrom.value = ''
  createdTo.value = ''
  applyFilters()
}

function goPage(nextPage: number) {
  if (nextPage < 1 || nextPage > totalPages.value || nextPage === page.value) return
  page.value = nextPage
  syncQuery()
  void loadOrders()
}

function applyRequestFilters() {
  requestPage.value = 1
  syncQuery()
  void loadAdjustmentRequests()
}

function goRequestPage(nextPage: number) {
  if (nextPage < 1 || nextPage > requestTotalPages.value || nextPage === requestPage.value) return
  requestPage.value = nextPage
  syncQuery()
  void loadAdjustmentRequests()
}

function reviewDate(order: AdminOrderItem) {
  return new Intl.DateTimeFormat('sv-SE', { timeZone: 'Asia/Shanghai' }).format(new Date(order.completedAt || order.createdAt))
}

onMounted(async () => {
  const { sourceType, sourceId, keyword: incoming } = route.query
  if (typeof incoming === 'string') keyword.value = incoming.slice(0, 128)
  syncQuery(true)
  void loadOrders()
  void loadAdjustmentRequests()
  if ((sourceType === 'recharge' || sourceType === 'instance_billing') &&
    typeof sourceId === 'string' && /^[1-9]\d*$/.test(sourceId) && Number.isSafeInteger(Number(sourceId))) {
    const sequence = ++detailSequence
    detailLoading.value = true
    try {
      const result = await api.orders.detail(sourceType, Number(sourceId))
      if (sequence === detailSequence) await openDetail(result.order as AdminOrderItem, true)
    } catch {
      if (sequence === detailSequence) detailError.value = true
    } finally {
      if (!selectedOrder.value) detailLoading.value = false
    }
  }
})
</script>

<template>
  <div class="kawaii-page space-y-5 animate-fade-in">
    <RouterLink v-if="review.origin" class="btn btn-secondary" :to="review.origin.path">{{ t('billingUX.returnBilling') }}</RouterLink>
    <p v-if="!selectedOrder && detailError" role="alert">{{ t('orderCenter.loadFailed') }}</p>
    <header class="page-header">
      <div>
        <h1 class="page-title text-themed">{{ t('orderCenter.title') }}</h1>
        <p class="mt-1 text-sm text-themed-muted">{{ t('orderCenter.description') }}</p>
      </div>
      <button class="btn btn-secondary btn-sm shrink-0" :disabled="loading" @click="loadOrders">
        <svg class="h-4 w-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 12a9 9 0 1 1-2.64-6.36" /><path d="M21 3v6h-6" /></svg>
        {{ t('common.refresh') }}
      </button>
    </header>

    <section class="card p-4">
      <div class="flex flex-wrap items-center gap-3">
        <select v-model="type" :aria-label="t('adminOrders.type')" class="input w-full sm:w-40" @change="status = ''; applyFilters()">
          <option v-for="item in typeOptions" :key="item.value" :value="item.value">{{ item.label }}</option>
        </select>
        <select v-model="status" :aria-label="t('common.status')" class="input w-full sm:w-40" @change="applyFilters">
          <option v-for="item in statusOptions" :key="item.value" :value="item.value">{{ item.label }}</option>
        </select>
        <input v-model="userId" inputmode="numeric" :aria-label="t('adminOrders.userId')" class="input w-full font-mono tabular-nums sm:w-36" :placeholder="t('adminOrders.userId')" @keyup.enter="applyFilters" />
        <div class="relative w-full sm:min-w-[220px] sm:flex-1">
          <svg class="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-themed-faint" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="11" cy="11" r="8" /><path d="m21 21-4.3-4.3" /></svg>
          <input v-model="keyword" maxlength="128" :aria-label="t('adminOrders.keyword')" class="input w-full pl-9" :placeholder="t('adminOrders.keyword')" @keyup.enter="applyFilters" />
        </div>
        <input v-model="createdFrom" class="input w-full sm:w-40" type="date" :aria-label="t('operations.from')" :title="t('operations.from')" @change="applyFilters" />
        <input v-model="createdTo" class="input w-full sm:w-40" type="date" :aria-label="t('operations.to')" :title="t('operations.to')" @change="applyFilters" />
        <button class="btn btn-primary" :disabled="loading" @click="applyFilters">{{ t('common.search') }}</button>
        <button class="btn btn-secondary" @click="clearFilters">
          <svg class="h-4 w-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8" /><path d="M3 3v5h5" /></svg>
          {{ t('common.reset') }}
        </button>
      </div>
    </section>

    <div v-if="error" role="alert" class="rounded-lg border border-rose-200 bg-rose-50 p-3 text-sm text-rose-700 dark:border-rose-500/20 dark:bg-rose-500/10 dark:text-rose-300">{{ error }}
      <button class="btn btn-secondary btn-sm" @click="loadOrders">{{ t('common.retry') }}</button>
    </div>

    <section v-if="!error" class="card overflow-hidden">
      <div v-if="loading" role="status" class="p-8 text-center text-sm text-themed-muted">{{ t('common.loading') }}</div>
      <div v-else-if="orders.length === 0" class="p-8 text-center text-sm text-themed-muted">{{ t('orderCenter.empty') }}</div>
      <template v-else>
        <div class="space-y-3 p-4 lg:hidden">
          <button
            v-for="order in orders"
            :key="order.id"
            type="button"
            class="block w-full rounded-lg border border-themed bg-themed-surface p-4 text-left text-sm transition-colors hover:bg-themed-hover"
            @click="openDetail(order)"
          >
            <div class="flex items-start justify-between gap-3">
              <div class="min-w-0">
                <div class="font-semibold text-themed">{{ orderTitle(order) }}</div>
                <div class="mt-1 break-all font-mono text-xs text-themed-muted">{{ order.orderNo }}</div>
              </div>
              <span :class="['badge border shrink-0', statusClass(order.status)]">{{ statusLabel(order) }}</span>
            </div>
            <div class="mt-3 grid gap-2 text-xs text-themed-muted sm:grid-cols-2">
              <div class="rounded-lg bg-themed-secondary p-2">
                <div class="text-[11px] font-medium uppercase tracking-wider text-themed-faint">{{ t('common.user') }}</div>
                <div class="mt-1 text-themed">{{ order.user?.username || `#${order.userId}` }}</div>
                <div class="mt-1 break-all">{{ order.user?.email || '-' }}</div>
              </div>
              <div class="rounded-lg bg-themed-secondary p-2">
                <div class="text-[11px] font-medium uppercase tracking-wider text-themed-faint">{{ t('adminOrders.amount') }}</div>
                <div class="mt-1 font-mono font-medium tabular-nums text-themed"><BillingAmount :amount="order.amount" :type="order.rawStatus" /></div>
                <div class="mt-1">{{ sourceLabel(order.sourceType) }}</div>
              </div>
              <div class="rounded-lg bg-themed-secondary p-2">
                <div class="text-[11px] font-medium uppercase tracking-wider text-themed-faint">{{ t('operations.instance') }}</div>
                <div class="mt-1 text-themed">{{ instanceName(order) }}</div>
              </div>
              <div class="rounded-lg bg-themed-secondary p-2">
                <div class="text-[11px] font-medium uppercase tracking-wider text-themed-faint">{{ t('adminOrders.time') }}</div>
                <div class="mt-1 font-mono tabular-nums text-themed">{{ formatTime(order.createdAt) }}</div>
              </div>
            </div>
            <div v-if="order.operationCase" class="mt-3">
              <span :class="['badge border', operationStatusClass(order.operationCase.status)]">
                {{ operationStatusLabel(order.operationCase.status) }}
              </span>
            </div>
          </button>
        </div>
        <div class="hidden overflow-hidden lg:block">
          <table class="w-full table-fixed divide-y divide-themed">
          <thead class="bg-themed-tertiary">
            <tr>
              <th class="w-[18%] px-4 py-2.5 text-left text-[11px] font-mono font-medium uppercase tracking-wider text-themed-faint">{{ t('orderCenter.order') }}</th>
              <th class="w-[12%] px-4 py-2.5 text-left text-[11px] font-mono font-medium uppercase tracking-wider text-themed-faint">{{ t('common.user') }}</th>
              <th class="w-[10%] px-4 py-2.5 text-left text-[11px] font-mono font-medium uppercase tracking-wider text-themed-faint">{{ t('adminOrders.type') }}</th>
              <th class="w-[10%] px-4 py-2.5 text-left text-[11px] font-mono font-medium uppercase tracking-wider text-themed-faint">{{ t('adminOrders.amount') }}</th>
              <th class="w-[10%] px-4 py-2.5 text-left text-[11px] font-mono font-medium uppercase tracking-wider text-themed-faint">{{ t('common.status') }}</th>
              <th class="w-[14%] px-4 py-2.5 text-left text-[11px] font-mono font-medium uppercase tracking-wider text-themed-faint">{{ t('operations.instance') }}</th>
              <th class="w-[16%] px-4 py-2.5 text-left text-[11px] font-mono font-medium uppercase tracking-wider text-themed-faint">{{ t('adminOrders.time') }}</th>
              <th class="w-[10%] px-4 py-2.5 text-right text-[11px] font-mono font-medium uppercase tracking-wider text-themed-faint">{{ t('common.actions') }}</th>
            </tr>
          </thead>
          <tbody class="divide-y divide-themed">
            <tr v-for="order in orders" :key="order.id" class="text-[13px] text-themed transition-colors hover:bg-themed-hover [&>td]:break-words">
              <td class="px-4 py-3">
                <div class="font-medium text-themed">{{ orderTitle(order) }}</div>
                <div class="font-mono text-xs text-themed-muted">{{ order.orderNo }}</div>
              </td>
              <td class="px-4 py-3">
                <div class="text-themed">{{ order.user?.username || `#${order.userId}` }}</div>
                <div class="text-xs text-themed-muted">{{ order.user?.email || '-' }}</div>
              </td>
              <td class="px-4 py-3 text-themed-muted">{{ sourceLabel(order.sourceType) }}</td>
              <td class="px-4 py-3 font-mono font-medium tabular-nums text-themed"><BillingAmount :amount="order.amount" :type="order.rawStatus" /></td>
              <td class="px-4 py-3">
                <span :class="['badge border', statusClass(order.status)]">{{ statusLabel(order) }}</span>
                <span
                  v-if="order.operationCase"
                  :class="['badge border ml-2', operationStatusClass(order.operationCase.status)]"
                >
                  {{ operationStatusLabel(order.operationCase.status) }}
                </span>
              </td>
              <td class="px-4 py-3 text-themed-muted">{{ instanceName(order) }}</td>
              <td class="px-4 py-3 font-mono tabular-nums text-themed-muted">{{ formatTime(order.createdAt) }}</td>
              <td class="px-4 py-3 text-right">
                <button class="btn btn-sm btn-secondary max-w-full whitespace-normal" @click="openDetail(order)">{{ t('common.details') }}</button>
              </td>
            </tr>
          </tbody>
        </table>
        </div>
      </template>

      <ListPagination class="border-t border-themed px-4" :page="page" :total="total"
        :page-size="pageSize" :disabled="loading" @change="goPage" />
    </section>

    <section class="card overflow-hidden">
      <div class="flex flex-col gap-3 border-b border-themed p-4 sm:flex-row sm:items-center sm:justify-between">
        <div>
          <h2 class="text-base font-semibold text-themed">{{ t('adminOrders.approvals') }}</h2>
          <p class="mt-1 text-sm text-themed-muted">{{ t('adminOrders.approvalsHint') }}</p>
        </div>
        <div class="flex items-center gap-2">
          <select v-model="requestStatus" :aria-label="t('adminOrders.approvals')" class="input w-32" @change="applyRequestFilters">
            <option v-for="item in requestStatusOptions" :key="item.value" :value="item.value">{{ item.label }}</option>
          </select>
          <button class="btn btn-secondary btn-sm shrink-0" :disabled="requestLoading" @click="loadAdjustmentRequests">
            <svg class="h-4 w-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 12a9 9 0 1 1-2.64-6.36" /><path d="M21 3v6h-6" /></svg>
            {{ t('common.refresh') }}
          </button>
        </div>
      </div>

      <div v-if="requestError" role="alert" class="m-4 rounded-lg border border-rose-200 bg-rose-50 p-3 text-sm text-rose-700 dark:border-rose-500/20 dark:bg-rose-500/10 dark:text-rose-300">{{ requestError }}
        <button class="btn btn-secondary btn-sm" @click="loadAdjustmentRequests">{{ t('common.retry') }}</button>
      </div>
      <div v-else-if="requestLoading" role="status" class="p-6 text-center text-sm text-themed-muted">{{ t('common.loading') }}</div>
      <div v-else-if="adjustmentRequests.length === 0" class="p-6 text-center text-sm text-themed-muted">{{ t('adminOrders.noRequests') }}</div>
      <template v-else>
        <div class="space-y-3 p-4 lg:hidden">
          <div v-for="request in adjustmentRequests" :key="request.id" class="rounded-lg border border-themed bg-themed-surface p-4 text-sm">
            <div class="flex items-start justify-between gap-3">
              <div class="min-w-0">
                <div class="font-semibold text-themed"><span class="font-mono tabular-nums">#{{ request.id }}</span> {{ adjustmentTypeLabel(request.requestType) }}</div>
                <div class="mt-1 break-words text-xs text-themed-muted">{{ request.reason }}</div>
              </div>
              <span :class="['badge border shrink-0', adjustmentStatusClass(request.status)]">
                {{ adjustmentStatusLabel(request.status) }}
              </span>
            </div>
            <div class="mt-3 grid gap-2 text-xs text-themed-muted sm:grid-cols-2">
              <div class="rounded-lg bg-themed-secondary p-2">
                <div class="text-[11px] font-medium uppercase tracking-wider text-themed-faint">{{ t('common.user') }}</div>
                <div class="mt-1 text-themed">{{ request.user.username }}</div>
                <div class="mt-1">{{ t('adminOrders.requester') }} {{ request.requestedBy.username }}</div>
              </div>
              <div class="rounded-lg bg-themed-secondary p-2">
                <div class="text-[11px] font-medium uppercase tracking-wider text-themed-faint">{{ t('adminOrders.balanceChange') }}</div>
                <div class="mt-1 font-mono font-medium tabular-nums" :class="balanceChange(request) >= 0 ? 'text-green-700 dark:text-green-300' : 'text-rose-700 dark:text-rose-300'">
                  {{ balanceChange(request) >= 0 ? '+' : '' }}{{ formatMoney(balanceChange(request)) }}
                </div>
              </div>
              <div class="rounded-lg bg-themed-secondary p-2">
                <div class="text-[11px] font-medium uppercase tracking-wider text-themed-faint">{{ t('adminOrders.source') }}</div>
                <div class="mt-1 font-mono text-themed">{{ request.orderNo || '-' }}</div>
                <div class="mt-1">{{ sourceLabel(request.sourceType) }}</div>
              </div>
              <div class="rounded-lg bg-themed-secondary p-2">
                <div class="text-[11px] font-medium uppercase tracking-wider text-themed-faint">{{ t('adminOrders.time') }}</div>
                <div class="mt-1 font-mono tabular-nums text-themed">{{ formatTime(request.createdAt) }}</div>
              </div>
            </div>
            <div class="mt-3 flex flex-wrap justify-end gap-2">
              <template v-if="request.status === 'pending'">
                <button class="btn btn-sm btn-danger max-w-full whitespace-normal" :disabled="reviewLoadingId !== null" @click="rejectAdjustmentRequest(request)">{{ t('adminOrders.reject') }}</button>
                <button class="btn btn-sm btn-primary max-w-full whitespace-normal" :disabled="reviewLoadingId !== null" @click="approveAdjustmentRequest(request)">{{ t('adminOrders.approve') }}</button>
              </template>
              <span v-else class="text-xs text-themed-muted">{{ request.reviewedBy?.username || '-' }}</span>
            </div>
          </div>
        </div>
        <div class="hidden overflow-hidden lg:block">
          <table class="w-full table-fixed divide-y divide-themed">
          <thead class="bg-themed-tertiary">
            <tr>
              <th class="w-[17%] px-4 py-2.5 text-left text-[11px] font-mono font-medium uppercase tracking-wider text-themed-faint">{{ t('adminOrders.request') }}</th>
              <th class="w-[14%] px-4 py-2.5 text-left text-[11px] font-mono font-medium uppercase tracking-wider text-themed-faint">{{ t('common.user') }}</th>
              <th class="w-[12%] px-4 py-2.5 text-left text-[11px] font-mono font-medium uppercase tracking-wider text-themed-faint">{{ t('adminOrders.balanceChange') }}</th>
              <th class="w-[14%] px-4 py-2.5 text-left text-[11px] font-mono font-medium uppercase tracking-wider text-themed-faint">{{ t('adminOrders.source') }}</th>
              <th class="w-[12%] px-4 py-2.5 text-left text-[11px] font-mono font-medium uppercase tracking-wider text-themed-faint">{{ t('common.status') }}</th>
              <th class="w-[14%] px-4 py-2.5 text-left text-[11px] font-mono font-medium uppercase tracking-wider text-themed-faint">{{ t('adminOrders.time') }}</th>
              <th class="w-[17%] px-4 py-2.5 text-right text-[11px] font-mono font-medium uppercase tracking-wider text-themed-faint">{{ t('common.actions') }}</th>
            </tr>
          </thead>
          <tbody class="divide-y divide-themed">
            <tr v-for="request in adjustmentRequests" :key="request.id" class="text-[13px] text-themed transition-colors hover:bg-themed-hover [&>td]:break-words">
              <td class="px-4 py-3">
                <div class="font-medium text-themed"><span class="font-mono tabular-nums">#{{ request.id }}</span> {{ adjustmentTypeLabel(request.requestType) }}</div>
                <div class="max-w-[260px] truncate text-xs text-themed-muted">{{ request.reason }}</div>
              </td>
              <td class="px-4 py-3">
                <div class="text-themed">{{ request.user.username }}</div>
                <div class="text-xs text-themed-muted">{{ t('adminOrders.requester') }} {{ request.requestedBy.username }}</div>
              </td>
              <td class="px-4 py-3 font-mono font-medium tabular-nums" :class="balanceChange(request) >= 0 ? 'text-green-700 dark:text-green-300' : 'text-rose-700 dark:text-rose-300'">
                {{ balanceChange(request) >= 0 ? '+' : '' }}{{ formatMoney(balanceChange(request)) }}
              </td>
              <td class="px-4 py-3 text-themed-muted">
                <div class="font-mono">{{ request.orderNo || '-' }}</div>
                <div class="text-xs">{{ sourceLabel(request.sourceType) }}</div>
              </td>
              <td class="px-4 py-3">
                <span :class="['badge border', adjustmentStatusClass(request.status)]">
                  {{ adjustmentStatusLabel(request.status) }}
                </span>
              </td>
              <td class="px-4 py-3 font-mono tabular-nums text-themed-muted">{{ formatTime(request.createdAt) }}</td>
              <td class="px-4 py-3 text-right">
                <div v-if="request.status === 'pending'" class="flex flex-wrap justify-end gap-2">
                  <button class="btn btn-sm btn-danger max-w-full whitespace-normal" :disabled="reviewLoadingId !== null" @click="rejectAdjustmentRequest(request)">{{ t('adminOrders.reject') }}</button>
                  <button class="btn btn-sm btn-primary max-w-full whitespace-normal" :disabled="reviewLoadingId !== null" @click="approveAdjustmentRequest(request)">{{ t('adminOrders.approve') }}</button>
                </div>
                <span v-else class="text-xs text-themed-muted">{{ request.reviewedBy?.username || '-' }}</span>
              </td>
            </tr>
          </tbody>
        </table>
        </div>
      </template>

      <ListPagination v-if="!requestError" class="border-t border-themed px-4" :page="requestPage" :total="requestTotal"
        :page-size="requestPageSize" :disabled="requestLoading" @change="goRequestPage" />
    </section>

    <div v-if="selectedOrder" class="fixed inset-0 z-50 flex justify-end bg-black/40 backdrop-blur-sm" @click.self="closeDetail">
      <aside v-dialog-focus role="dialog" aria-modal="true" aria-labelledby="admin-order-title" @keydown.esc.stop="closeDetail"
        class="order-drawer-panel rounded-lg break-words h-full w-full max-w-xl overflow-y-auto bg-themed-surface p-6 shadow-2xl">
        <div class="flex items-start justify-between gap-4">
          <div class="min-w-0">
            <h2 id="admin-order-title" class="text-xl font-semibold text-themed">{{ orderTitle(selectedOrder) }}</h2>
            <p class="mt-1 break-all font-mono text-sm text-themed-muted">{{ selectedOrder.orderNo }}</p>
            <div v-if="!actionLoading && !detailError && !detailLoading" class="mt-3 flex flex-wrap gap-3 text-sm">
              <RouterLink v-if="review.origin" class="underline" :to="review.origin.path">{{ t('billingUX.returnBilling') }}</RouterLink>
              <RouterLink v-else class="underline" :to="{ name: 'admin-billing', query: { tab: 'reconciliation', date: reviewDate(selectedOrder) } }">{{ t('billingUX.reconcile') }}</RouterLink>
              <RouterLink class="underline" :to="{ name: 'admin-logs', query: { orderNo: selectedOrder.orderNo } }">{{ t('billingUX.openLog') }}</RouterLink>
            </div>
          </div>
          <button class="btn btn-ghost btn-sm shrink-0" :aria-label="t('common.close')" :disabled="actionLoading" @click="closeDetail">
            <svg class="h-5 w-5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M18 6 6 18" /><path d="m6 6 12 12" /></svg>
          </button>
        </div>

        <div v-if="detailLoading" role="status" class="mt-6 text-sm text-themed-muted">{{ t('common.loading') }}</div>
        <div v-else-if="detailError" class="mt-6 flex flex-wrap items-center gap-3" role="alert">
          {{ t('orderCenter.detailFailed') }}
          <button class="btn btn-secondary" @click="openDetail(selectedOrder)">{{ t('common.retry') }}</button>
        </div>
        <dl v-else class="mt-6 grid gap-3 text-sm">
          <div class="grid grid-cols-3 gap-3"><dt class="text-xs uppercase tracking-wider text-themed-faint">{{ t('common.user') }}</dt><dd class="col-span-2 text-themed">{{ selectedOrder.user?.username || `#${selectedOrder.userId}` }}</dd></div>
          <div class="grid grid-cols-3 gap-3"><dt class="text-xs uppercase tracking-wider text-themed-faint">{{ t('common.status') }}</dt><dd class="col-span-2 text-themed">{{ statusLabel(selectedOrder) }}</dd></div>
          <div class="grid grid-cols-3 gap-3"><dt class="text-xs uppercase tracking-wider text-themed-faint">{{ t('adminOrders.amount') }}</dt><dd class="col-span-2 font-mono tabular-nums text-themed"><BillingAmount :amount="selectedOrder.amount" :type="selectedOrder.rawStatus" /></dd></div>
          <div class="grid grid-cols-3 gap-3"><dt class="text-xs uppercase tracking-wider text-themed-faint">{{ selectedOrder.status === 'pending' ? t('adminOrders.estimated') : t('adminOrders.credited') }}</dt><dd class="col-span-2 font-mono tabular-nums text-themed">{{ selectedOrder.actualAmount === null ? '-' : formatMoney(selectedOrder.actualAmount) }}</dd></div>
          <div class="grid grid-cols-3 gap-3"><dt class="text-xs uppercase tracking-wider text-themed-faint">{{ t('adminOrders.fee') }}</dt><dd class="col-span-2 font-mono tabular-nums text-themed">{{ formatMoney(selectedOrder.fee) }}</dd></div>
          <div class="grid grid-cols-3 gap-3"><dt class="text-xs uppercase tracking-wider text-themed-faint">{{ t('adminOrders.channel') }}</dt><dd class="col-span-2 text-themed">{{ selectedOrder.provider?.name || (selectedOrder.paymentMethod === 'balance' ? t('adminOrders.balance') : selectedOrder.paymentMethod) || '-' }}</dd></div>
          <div v-if="selectedOrder.providerStatusSummary" class="grid grid-cols-3 gap-3">
            <dt class="text-xs uppercase tracking-wider text-themed-faint">{{ t('adminOrders.summary') }}</dt>
            <dd class="col-span-2 text-themed">
              <div>{{ t('adminOrders.rawStatus') }} {{ selectedOrder.providerStatusSummary.rawStatus }}</div>
              <div>{{ t('orderCenter.tradeNo') }} <span class="font-mono">{{ selectedOrder.providerStatusSummary.tradeNo || '-' }}</span></div>
              <div>{{ t('adminOrders.callbackAt') }} <span class="font-mono tabular-nums">{{ formatTime(selectedOrder.providerStatusSummary.callbackAt) }}</span></div>
            </dd>
          </div>
          <div class="grid grid-cols-3 gap-3"><dt class="text-xs uppercase tracking-wider text-themed-faint">{{ t('orderCenter.tradeNo') }}</dt><dd class="col-span-2 break-all font-mono text-themed">{{ selectedOrder.tradeNo || '-' }}</dd></div>
          <div class="grid grid-cols-3 gap-3"><dt class="text-xs uppercase tracking-wider text-themed-faint">{{ t('operations.instance') }}</dt><dd class="col-span-2 text-themed">{{ instanceName(selectedOrder) }}</dd></div>
          <div class="grid grid-cols-3 gap-3"><dt class="text-xs uppercase tracking-wider text-themed-faint">{{ t('orderCenter.period') }}</dt><dd class="col-span-2 text-themed">{{ selectedOrder.months ? t('orderCenter.months', { months: selectedOrder.months }) : '-' }}</dd></div>
          <div class="grid grid-cols-3 gap-3"><dt class="text-xs uppercase tracking-wider text-themed-faint">{{ t('orderCenter.start') }}</dt><dd class="col-span-2 font-mono tabular-nums text-themed">{{ formatTime(selectedOrder.periodStart) }}</dd></div>
          <div class="grid grid-cols-3 gap-3"><dt class="text-xs uppercase tracking-wider text-themed-faint">{{ t('orderCenter.end') }}</dt><dd class="col-span-2 font-mono tabular-nums text-themed">{{ formatTime(selectedOrder.periodEnd) }}</dd></div>
          <div class="grid grid-cols-3 gap-3"><dt class="text-xs uppercase tracking-wider text-themed-faint">{{ t('common.createdAt') }}</dt><dd class="col-span-2 font-mono tabular-nums text-themed">{{ formatTime(selectedOrder.createdAt) }}</dd></div>
          <div class="grid grid-cols-3 gap-3"><dt class="text-xs uppercase tracking-wider text-themed-faint">{{ t('adminOrders.completedAt') }}</dt><dd class="col-span-2 font-mono tabular-nums text-themed">{{ formatTime(selectedOrder.completedAt) }}</dd></div>
          <div class="grid grid-cols-3 gap-3"><dt class="text-xs uppercase tracking-wider text-themed-faint">{{ t('orderCenter.failure') }}</dt><dd class="col-span-2 text-themed">{{ selectedOrder.failReason || '-' }}</dd></div>
          <div class="grid grid-cols-3 gap-3"><dt class="text-xs uppercase tracking-wider text-themed-faint">{{ t('orderCenter.remark') }}</dt><dd class="col-span-2 text-themed">{{ selectedOrder.remark || '-' }}</dd></div>
        </dl>

        <div v-if="actionMessage" role="status" class="mt-5 rounded-lg border border-green-200 bg-green-50 p-3 text-sm text-green-700 dark:border-green-500/20 dark:bg-green-500/10 dark:text-green-300">{{ actionMessage }}</div>
        <div v-if="actionError" role="alert" class="mt-5 rounded-lg border border-rose-200 bg-rose-50 p-3 text-sm text-rose-700 dark:border-rose-500/20 dark:bg-rose-500/10 dark:text-rose-300">{{ actionError }}</div>

        <section v-if="!detailLoading && !detailError" class="mt-6 border-t border-themed pt-5">
          <div class="flex items-center justify-between gap-3">
            <div>
              <h3 class="text-base font-semibold text-themed">{{ t('adminOrders.caseTitle') }}</h3>
              <p class="mt-1 text-sm text-themed-muted">{{ t('adminOrders.caseHint') }}</p>
            </div>
            <span :class="['badge border shrink-0', operationStatusClass(selectedOrder.operationCase?.status)]">
              {{ operationStatusLabel(selectedOrder.operationCase?.status) }}
            </span>
          </div>

          <div v-if="selectedOrder.operationCase" class="mt-4 rounded-lg border border-themed bg-themed-secondary p-3 text-sm">
            <div class="grid gap-2 text-themed-muted">
              <div>{{ t('adminOrders.lastUpdate') }} {{ selectedOrder.operationCase.updatedBy?.username || selectedOrder.operationCase.createdBy?.username || '-' }} · <span class="font-mono tabular-nums">{{ formatTime(selectedOrder.operationCase.updatedAt) }}</span></div>
              <div>{{ t('adminOrders.reason') }} <span class="text-themed">{{ selectedOrder.operationCase.reason }}</span></div>
              <div v-if="selectedOrder.operationCase.result">{{ t('adminOrders.result') }} <span class="text-themed">{{ selectedOrder.operationCase.result }}</span></div>
              <div v-if="selectedOrder.operationCase.balanceAdjustmentRequest">
                {{ t('adminOrders.relatedApproval') }}
                <span class="text-themed"><span class="font-mono tabular-nums">#{{ selectedOrder.operationCase.balanceAdjustmentRequest.id }}</span> · {{ adjustmentTypeLabel(selectedOrder.operationCase.balanceAdjustmentRequest.requestType) }} · {{ adjustmentStatusLabel(selectedOrder.operationCase.balanceAdjustmentRequest.status) }}</span>
              </div>
            </div>
          </div>

          <div class="mt-4 grid gap-3">
            <label class="block text-sm">
              <span class="mb-1.5 block text-xs font-medium uppercase tracking-wider text-themed-faint">{{ t('adminOrders.caseStatus') }}</span>
              <select v-model="operationStatus" class="input" :disabled="actionLoading">
                <option v-for="item in operationStatusOptions" :key="item.value" :value="item.value">{{ item.label }}</option>
              </select>
            </label>
            <label class="block text-sm">
              <span class="mb-1.5 block text-xs font-medium uppercase tracking-wider text-themed-faint">{{ t('adminOrders.reason') }}</span>
              <textarea v-model="operationReason" class="input min-h-[84px]" :placeholder="t('adminOrders.reasonHint')" :disabled="actionLoading" />
            </label>
            <label class="block text-sm">
              <span class="mb-1.5 block text-xs font-medium uppercase tracking-wider text-themed-faint">{{ t('adminOrders.result') }}</span>
              <textarea v-model="operationResult" class="input min-h-[72px]" :placeholder="t('adminOrders.resultHint')" :disabled="actionLoading" />
            </label>
            <label class="flex items-center gap-2 text-sm text-themed">
              <input v-model="operationCreateRefundRequest" type="checkbox" class="h-4 w-4 accent-primary-500" :disabled="actionLoading || hasPendingRefundRequest" />
              <span>{{ t('adminOrders.requestRefund') }}</span>
            </label>
            <label class="block text-sm">
              <span class="mb-1.5 block text-xs font-medium uppercase tracking-wider text-themed-faint">{{ t('adminOrders.refundAmount') }}</span>
              <input v-model="operationRefundAmount" class="input font-mono tabular-nums" :placeholder="t('adminOrders.refundHint')" :disabled="actionLoading || !operationCreateRefundRequest" />
            </label>
            <p v-if="operationCreateRefundRequest && selectedOrder.sourceType === 'recharge'" class="text-sm text-amber-700 dark:text-amber-300">
              {{ t('adminOrders.reclaimHint') }}
            </p>
            <p v-if="hasPendingRefundRequest" class="text-sm text-amber-600 dark:text-amber-400">{{ t('adminOrders.pendingRefund') }}</p>
            <button class="btn btn-primary justify-self-start" :disabled="actionLoading" @click="saveOperationCase">{{ t('adminOrders.saveCase') }}</button>
          </div>
        </section>

        <section v-if="!detailLoading && !detailError && selectedOrder.sourceType === 'recharge'" class="mt-6 border-t border-themed pt-5">
          <h3 class="text-base font-semibold text-themed">{{ t('adminOrders.rechargeTitle') }}</h3>
          <p class="mt-1 text-sm text-themed-muted">{{ t('adminOrders.rechargeHint') }}</p>
          <div class="mt-4 grid gap-3">
            <label class="block text-sm">
              <span class="mb-1.5 block text-xs font-medium uppercase tracking-wider text-themed-faint">{{ t('orderCenter.tradeNo') }}</span>
              <input v-model="completeTradeNo" class="input font-mono" :placeholder="t('adminOrders.tradeHint')" :disabled="!canCompleteRecharge || actionLoading" />
            </label>
            <label class="block text-sm">
              <span class="mb-1.5 block text-xs font-medium uppercase tracking-wider text-themed-faint">{{ t('adminOrders.creditAmount') }}</span>
              <input v-model="completeActualAmount" class="input font-mono tabular-nums" :placeholder="t('adminOrders.creditHint')" :disabled="!canCompleteRecharge || actionLoading" />
            </label>
            <div class="flex flex-wrap gap-2">
              <button class="btn btn-primary" :disabled="!canCompleteRecharge || actionLoading" @click="completeRecharge">{{ t('adminOrders.complete') }}</button>
            </div>
            <label class="block text-sm">
              <span class="mb-1.5 block text-xs font-medium uppercase tracking-wider text-themed-faint">{{ t('orderCenter.failure') }}</span>
              <textarea v-model="failReason" class="input min-h-[84px]" :placeholder="t('adminOrders.failureHint')" :disabled="!canFailRecharge || actionLoading" />
            </label>
            <button class="btn btn-danger justify-self-start" :disabled="!canFailRecharge || actionLoading" @click="failRecharge">{{ t('adminOrders.markFailed') }}</button>
          </div>
        </section>

        <section v-if="!detailLoading && !detailError" class="mt-6 border-t border-themed pt-5">
          <h3 class="text-base font-semibold text-themed">{{ t('adminOrders.adjustTitle') }}</h3>
          <p class="mt-1 text-sm text-themed-muted">{{ selectedOrder.sourceType === 'recharge' ? t('adminOrders.rechargeAdjustHint') : t('adminOrders.adjustHint') }}</p>
          <div class="mt-4 grid gap-3">
            <label class="block text-sm">
              <span class="mb-1.5 block text-xs font-medium uppercase tracking-wider text-themed-faint">{{ t('adminOrders.adjustAmount') }}</span>
              <input v-model="adjustmentAmount" class="input font-mono tabular-nums" :placeholder="t('adminOrders.adjustAmountHint')" :disabled="actionLoading" />
            </label>
            <label class="block text-sm">
              <span class="mb-1.5 block text-xs font-medium uppercase tracking-wider text-themed-faint">{{ t('adminOrders.adjustReason') }}</span>
              <textarea v-model="adjustmentRemark" class="input min-h-[84px]" :placeholder="t('adminOrders.adjustReasonHint')" :disabled="actionLoading" />
            </label>
            <button class="btn btn-primary justify-self-start" :disabled="actionLoading" @click="adjustBalance">{{ t('adminOrders.submitAdjustment') }}</button>
          </div>
        </section>
      </aside>
    </div>
  </div>
</template>

<style scoped>
.order-drawer-panel {
  animation: order-drawer-in 0.24s cubic-bezier(0.16, 1, 0.3, 1);
}

@keyframes order-drawer-in {
  from {
    transform: translateX(24px);
    opacity: 0;
  }
  to {
    transform: translateX(0);
    opacity: 1;
  }
}

@media (prefers-reduced-motion: reduce) {
  *,
  ::before,
  ::after {
    animation-duration: 0.001ms !important;
    transition-duration: 0.001ms !important;
  }
}
</style>
