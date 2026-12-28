<script setup lang="ts">
import { computed } from 'vue'
import { useI18n } from 'vue-i18n'
import type { RechargePayment } from '@/composables/useRechargePayment'
import { formatMoney } from '@/utils/formatters'

const { t, locale } = useI18n()
const props = defineProps<{ payment: RechargePayment }>()
const manualPaymentInfo = computed(() => props.payment.manualPaymentInfo)
function close() {
  props.payment.manualPaymentInfo = null
}
</script>

<template>
  <Teleport to="body">
    <div v-if="manualPaymentInfo" class="modal-overlay" @click.self="close()">
      <div v-dialog-focus role="dialog" aria-modal="true" :aria-label="t('wallet.manualPaymentTitle')"
        class="modal-content max-w-lg [overflow-wrap:anywhere]" @keydown.esc.stop="close()">
        <div class="modal-header">
          <div>
            <h3 class="modal-title">{{ $t('wallet.manualPaymentTitle') }}</h3>
            <p class="mt-1 text-sm text-themed-muted">{{ $t('wallet.manualPaymentDesc') }}</p>
          </div>
          <button :aria-label="t('common.close')" class="btn btn-ghost btn-sm rounded-lg" @click="close()">
            <svg class="h-5 w-5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12" />
            </svg>
          </button>
        </div>

        <div class="modal-body space-y-4">
          <div class="grid gap-3 rounded-xl border border-themed bg-themed-secondary p-4 text-sm sm:grid-cols-2">
            <div>
              <div class="text-xs font-medium uppercase tracking-[0.18em] text-themed-muted">{{ $t('wallet.orderNo') }}</div>
              <div class="mt-1 break-all font-mono font-semibold text-themed">{{ manualPaymentInfo.orderNo }}</div>
            </div>
            <div>
              <div class="text-xs font-medium uppercase tracking-[0.18em] text-themed-muted">{{ $t('wallet.payableAmount') }}</div>
              <div class="mt-1 font-mono font-semibold text-themed tabular-nums">¥{{ formatMoney(manualPaymentInfo.payableAmount, locale) }}</div>
            </div>
            <div v-if="manualPaymentInfo.providerName">
              <div class="text-xs font-medium uppercase tracking-[0.18em] text-themed-muted">{{ $t('wallet.paymentChannel') }}</div>
              <div class="mt-1 font-semibold text-themed">{{ manualPaymentInfo.providerName }}</div>
            </div>
            <div>
              <div class="text-xs font-medium uppercase tracking-[0.18em] text-themed-muted">{{ $t('wallet.estimatedAmount') }}</div>
              <div class="mt-1 font-mono font-semibold text-themed tabular-nums">¥{{ formatMoney(manualPaymentInfo.actualAmount ?? manualPaymentInfo.payableAmount, locale) }}</div>
            </div>
          </div>

          <div>
            <div class="mb-2 text-sm font-medium text-themed">{{ $t('wallet.manualPaymentInstructions') }}</div>
            <pre class="max-h-80 whitespace-pre-wrap break-words rounded-lg border border-themed bg-themed p-4 text-sm leading-6 text-themed">{{ manualPaymentInfo.instructions }}</pre>
          </div>

          <div class="rounded-lg border border-amber-500/20 bg-amber-500/10 p-3 text-sm text-amber-700 dark:text-amber-300">
            {{ $t('wallet.manualPaymentPendingHint') }}
          </div>
          <p class="text-sm">{{ t('billingUX.paymentHint') }}</p>
          <p v-if="payment.receipt?.orderNo === manualPaymentInfo.orderNo" role="status" class="text-sm font-medium">
            {{ payment.receipt.message }}
          </p>
        </div>

        <div class="modal-footer flex-wrap gap-2">
          <button class="btn btn-primary h-auto whitespace-normal" :disabled="!!payment.busyOrderNo" @click="payment.run('verify', manualPaymentInfo.orderNo)">
            {{ payment.action === 'verify' ? t('wallet.verifyingPayment') : t('billingUX.verifyPayment') }}
          </button>
          <button class="btn btn-secondary" @click="close()">{{ t('billingUX.closeInfo') }}</button>
        </div>
      </div>
    </div>
  </Teleport>
</template>
