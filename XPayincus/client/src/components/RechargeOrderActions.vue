<script setup lang="ts">
import { useI18n } from 'vue-i18n'
import { isOrderExpired, type RechargePayment } from '@/composables/useRechargePayment'

const { t } = useI18n()
defineProps<{
  payment: RechargePayment
  orderNo: string
  status: string
  expiredAt: string | null
  providerName?: string
  payableAmount?: number
}>()
</script>

<template>
  <div v-if="status === 'pending' || status === 'paid'" class="flex flex-wrap items-center gap-2" :aria-busy="payment.busyOrderNo === orderNo">
    <button class="btn btn-sm btn-primary h-auto whitespace-normal" :disabled="!!payment.busyOrderNo" @click="payment.run('verify', orderNo, undefined, payableAmount)">
      {{ payment.busyOrderNo === orderNo && payment.action === 'verify' ? t('wallet.verifyingPayment') : t('billingUX.verifyPayment') }}
    </button>
    <template v-if="status === 'pending' && !isOrderExpired(expiredAt) && !payment.checkingReturn && !(payment.returnFailed && payment.returnedOrderNo === orderNo) && !(payment.receipt?.orderNo === orderNo && payment.receipt.status === 'unknown')">
      <button class="btn btn-sm btn-secondary" :disabled="!!payment.busyOrderNo" @click="payment.run('repay', orderNo, providerName)">
        {{ payment.busyOrderNo === orderNo && payment.action === 'repay' ? t('common.processing') : t('operations.repay') }}
      </button>
      <button class="btn btn-sm btn-ghost text-rose-600" :disabled="!!payment.busyOrderNo" @click="payment.run('cancel', orderNo)">
        {{ payment.busyOrderNo === orderNo && payment.action === 'cancel' ? t('common.processing') : t('operations.cancel') }}
      </button>
    </template>
    <span v-else-if="status === 'pending' && isOrderExpired(expiredAt)" class="text-sm text-rose-600">{{ t('wallet.orderExpired') }}</span>
  </div>
</template>
