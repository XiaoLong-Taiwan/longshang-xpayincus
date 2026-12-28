<script setup lang="ts">
import { useI18n } from 'vue-i18n'
import type { RechargePayment } from '@/composables/useRechargePayment'
import { formatDate, formatMoney } from '@/utils/formatters'

defineProps<{ payment: RechargePayment }>()
const { t, locale } = useI18n()
</script>

<template>
  <div v-if="payment.receipt || payment.checkingReturn || payment.returnFailed" role="status" class="card space-y-2 p-4 text-sm [overflow-wrap:anywhere]">
    <p v-if="payment.checkingReturn">{{ t('billingUX.checking') }}</p>
    <template v-else-if="payment.returnFailed">
      <p>{{ t('billingUX.verifyUnknown') }}</p>
      <button class="btn btn-secondary" :disabled="!!payment.busyOrderNo" @click="payment.resume()">{{ t('common.retry') }}</button>
    </template>
    <template v-else-if="payment.receipt">
      <p class="font-medium">{{ payment.receipt.message }}</p>
      <div class="flex flex-wrap gap-x-4 gap-y-1 font-mono tabular-nums">
        <span>{{ t('wallet.orderNo') }} {{ payment.receipt.orderNo }}</span>
        <span v-if="payment.receipt.amount != null">{{ t('wallet.payableAmount') }} ¥{{ formatMoney(payment.receipt.amount, locale) }}</span>
      </div>
      <p class="text-themed-muted">{{ t(payment.receipt.status === 'unknown' ? 'billingUX.checkFailed' : 'billingUX.lastChecked', { time: formatDate(payment.receipt.checkedAt, locale) }) }}</p>
      <button v-if="['unknown', 'pending', 'paid'].includes(payment.receipt.status)" class="btn btn-secondary"
        :disabled="!!payment.busyOrderNo" @click="payment.run('verify', payment.receipt.orderNo)">
        {{ payment.busyOrderNo ? t('wallet.verifyingPayment') : t('orderCenter.verify') }}
      </button>
    </template>
  </div>
</template>
