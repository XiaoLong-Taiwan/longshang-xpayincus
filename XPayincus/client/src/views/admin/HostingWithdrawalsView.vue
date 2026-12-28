<script setup lang="ts">
import { confirmAction } from '@/composables/useActionConfirmation'
import { onActivated, onDeactivated, onMounted, onUnmounted, ref } from 'vue'
import { useRoute } from 'vue-router'
import { useI18n } from 'vue-i18n'
import api from '@/api/admin'
import ListPagination from '@/components/ListPagination.vue'
import WithdrawalProgress from '@/components/WithdrawalProgress.vue'
import { useToast } from '@/stores/toast'
import { formatDate, formatMoney } from '@/utils/formatters'

const { t, locale } = useI18n()
const toast = useToast()
type Row = Awaited<ReturnType<typeof api.admin.getHostingWithdrawals>>['withdrawals'][number] & {
  userId?: number
  actualAmount?: number
}
const route = useRoute()
const statuses = ['pending', 'approved', 'processing', 'paid', 'failed', 'rejected', 'completed']
const rows = ref<Row[]>([])
const loading = ref(false)
const loadFailed = ref(false)
const checked = ref<number>()
const page = ref(1)
const pageSize = 20
const total = ref(0)
const pending = ref<number>()
const statusFilter = ref('')
const busyIds = ref(new Set<number>())
const forms = ref<Record<number, { paymentMethod: string; paymentReference: string; paymentProof: string; reason: string }>>({})
let sequence = 0
let active = false
let requestedPage = 1

async function load(next = requestedPage) {
  requestedPage = next
  const request = ++sequence
  const status = statusFilter.value || undefined
  loading.value = true
  try {
    const response = await api.admin.getHostingWithdrawals({ page: next, pageSize, status })
    if (request !== sequence) return
    const last = Math.max(1, Math.ceil(response.total / response.pageSize))
    if (next > last) {
      await load(last)
      return
    }
    for (const row of response.withdrawals) {
      forms.value[row.id] ||= { paymentMethod: '', paymentReference: '', paymentProof: '', reason: '' }
    }
    rows.value = response.withdrawals
    page.value = response.page
    total.value = response.total
    checked.value = Date.now()
    loadFailed.value = false
    pending.value = status === 'pending' ? response.total : undefined
    if (status !== 'pending') {
      void api.admin.getHostingWithdrawals({ page: 1, pageSize: 1, status: 'pending' }).then(result => {
        if (request === sequence) pending.value = result.total
      }).catch(() => { /* A missing count must not replace the list or imply zero. */ })
    }
  } catch {
    if (request === sequence) loadFailed.value = true
  } finally {
    if (request === sequence) loading.value = false
  }
}

function filterPending() {
  statusFilter.value = 'pending'
  void load(1)
}

async function update(row: Row, status: 'approved' | 'processing' | 'paid' | 'failed') {
  if (busyIds.value.has(row.id) || loading.value || loadFailed.value) return
  const form = forms.value[row.id]
  if (status === 'paid' && (!form.paymentMethod.trim() || !form.paymentReference.trim() || !form.paymentProof.trim())) {
    toast.error(t('admin.hostingWithdrawals.proofRequired'))
    return
  }
  if (status === 'failed' && !form.reason.trim()) {
    toast.error(t('admin.hostingWithdrawals.reasonRequired'))
    return
  }
  if (!await confirmAction(t('admin.hostingWithdrawals.confirm', { status: t(`billingUX.w_${status}`), id: row.id }))) return
  if (!active || busyIds.value.has(row.id) || loading.value || loadFailed.value ||
      !rows.value.some(item => item.id === row.id && item.status === row.status)) return
  busyIds.value.add(row.id)
  try {
    if (status === 'approved') {
      await api.admin.approveHostingWithdrawal(row.id)
    } else {
      await api.admin.updateHostingWithdrawalPayment(row.id, {
        status,
        ...(status === 'paid' && { paymentMethod: form.paymentMethod, paymentReference: form.paymentReference, paymentProof: form.paymentProof }),
        ...(status === 'failed' && { reason: form.reason })
      })
    }
    if (active) toast.success(t('admin.hostingWithdrawals.updateSuccess'))
  } catch {
    if (active) toast.error(t('admin.hostingWithdrawals.updateFailed'))
  } finally {
    // Even a timed out submission can have committed. Require a fresh list before retrying.
    if (active) await load()
    busyIds.value.delete(row.id)
  }
}

function activate() {
  if (active) return
  active = true
  const status = route.query.status
  if (typeof status === 'string' && statuses.includes(status)) {
    statusFilter.value = status
    requestedPage = 1
  }
  void load()
}
function reset() {
  active = false
  sequence++
  rows.value = []
  forms.value = {}
  checked.value = undefined
  pending.value = undefined
  total.value = 0
}
onMounted(activate)
onActivated(activate)
onDeactivated(reset)
onUnmounted(reset)
</script>

<template>
  <div class="space-y-5">
    <header class="flex flex-wrap items-center justify-between gap-3">
      <div>
        <h1 class="page-title">{{ t('admin.hostingWithdrawals.title') }}</h1>
        <p class="mt-1 text-sm text-themed-muted">{{ t('admin.hostingWithdrawals.description') }}</p>
      </div>
      <button class="btn btn-secondary" :disabled="loading" @click="load()">{{ t('common.refresh') }}</button>
    </header>
    <div class="flex flex-wrap items-center gap-3">
      <button class="btn btn-primary" :disabled="loading" @click="filterPending">{{ t('billingUX.pendingCount', { count: pending ?? '—' }) }}</button>
      <label class="flex min-w-0 items-center gap-2 text-sm">
        {{ t('common.status') }}
        <select v-model="statusFilter" class="input min-w-0" :disabled="loading" @change="load(1)">
          <option value="">{{ t('common.all') }}</option>
          <option v-for="value in statuses" :key="value" :value="value">{{ t(`billingUX.w_${value}`) }}</option>
        </select>
      </label>
      <p v-if="checked" class="text-sm text-themed-muted">{{ t('billingUX.lastChecked', { time: formatDate(checked, locale) }) }}</p>
    </div>
    <div v-if="loadFailed" role="alert" class="flex flex-wrap items-center gap-3 text-sm text-rose-600">
      {{ t('admin.hostingWithdrawals.loadFailed') }}
      <span v-if="checked">{{ t('billingUX.outdated') }}</span>
      <button class="btn btn-secondary" :disabled="loading" @click="load()">{{ t('common.retry') }}</button>
    </div>
    <p v-if="loading" role="status" class="text-sm text-themed-muted">{{ t('common.loading') }}</p>
    <div v-else-if="!loadFailed && !rows.length" class="py-12 text-center text-sm text-themed-muted">{{ t('admin.hostingWithdrawals.empty') }}</div>
    <div class="divide-y divide-themed">
      <article v-for="row in rows" :key="row.id" class="grid gap-4 py-5 [overflow-wrap:anywhere] lg:grid-cols-[minmax(12rem,0.8fr)_minmax(0,1.2fr)]" :aria-busy="busyIds.has(row.id)">
        <div class="space-y-1 text-sm">
          <h2 class="font-semibold text-themed">{{ row.username || (row.userId ? 'UID ' + row.userId : '') }}</h2>
          <p class="font-mono tabular-nums">¥{{ formatMoney(row.amount, locale) }} · {{ row.target }}</p>
          <p v-if="row.actualAmount != null" class="tabular-nums">{{ t('billingUX.payout') }} ¥{{ formatMoney(row.actualAmount, locale) }}</p>
          <WithdrawalProgress :row="row">
            <p v-if="row.paymentReference">{{ t('admin.hostingWithdrawals.paymentReference') }} · {{ row.paymentReference }}</p>
            <p v-if="row.paymentProof">{{ t('admin.hostingWithdrawals.paymentProof') }} · {{ row.paymentProof }}</p>
          </WithdrawalProgress>
        </div>
        <fieldset v-if="row.target === 'usdt' && ['pending','approved','processing'].includes(row.status)" class="min-w-0 space-y-2" :disabled="busyIds.has(row.id) || loadFailed || loading">
          <legend class="sr-only">{{ t('billingUX.withdrawalId', { id: row.id }) }}</legend>
          <button v-if="row.status === 'pending'" class="btn btn-secondary" @click="update(row, 'approved')">{{ t('admin.hostingWithdrawals.action_approve') }}</button>
          <button v-else-if="row.status === 'approved'" class="btn btn-secondary" @click="update(row, 'processing')">{{ t('admin.hostingWithdrawals.action_processing') }}</button>
          <div v-else class="grid gap-3 text-sm sm:grid-cols-2">
            <label>{{ t('admin.hostingWithdrawals.paymentMethod') }}<input v-model="forms[row.id].paymentMethod" maxlength="80" class="input w-full" /></label>
            <label>{{ t('admin.hostingWithdrawals.paymentReference') }}<input v-model="forms[row.id].paymentReference" maxlength="256" class="input w-full" /></label>
            <label class="sm:col-span-2">{{ t('admin.hostingWithdrawals.paymentProof') }}<textarea v-model="forms[row.id].paymentProof" maxlength="2000" class="input min-h-20 w-full" /></label>
            <button class="btn btn-primary sm:col-span-2" @click="update(row, 'paid')">{{ t('admin.hostingWithdrawals.action_paid') }}</button>
            <label class="sm:col-span-2">{{ t('admin.hostingWithdrawals.failureReason') }}<input v-model="forms[row.id].reason" maxlength="500" class="input w-full" /></label>
            <button class="btn btn-danger sm:col-span-2" @click="update(row, 'failed')">{{ t('admin.hostingWithdrawals.action_failed') }}</button>
          </div>
        </fieldset>
      </article>
    </div>
    <ListPagination :page="page" :total="total" :page-size="pageSize" :disabled="loading || loadFailed" @change="load" />
  </div>
</template>
