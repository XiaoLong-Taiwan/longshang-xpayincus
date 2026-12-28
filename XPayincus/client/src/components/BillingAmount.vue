<script setup lang="ts">
import { computed } from 'vue'
import { useI18n } from 'vue-i18n'
import { formatMoney } from '@/utils/formatters'

const props = defineProps<{
  amount: number | string | null | undefined
  type?: string
  frozen?: boolean
  ledger?: boolean
}>()
const { t, locale } = useI18n()
const amount = computed(() => props.amount == null || props.amount === '' ? NaN : Number(props.amount))
const direction = computed(() => {
  if (props.frozen) return t('billingUX.frozen')
  if (props.type === 'refund' || props.type === 'transfer_refund' || props.type === 'refunded') return t('billingUX.refund')
  if (amount.value === 0) return t('billingUX.unchanged')
  if (props.ledger) return amount.value > 0 ? t('billingUX.credit') : t('billingUX.debit')
  if (billingDebitTypes.includes(props.type || '')) return t('billingUX.debit')
  return props.type === 'completed' ? t('billingUX.credit') : ''
})
const billingDebitTypes = ['newPurchase', 'renew', 'upgrade', 'downgrade', 'transfer_fee']
</script>

<template>
  <span class="inline-flex max-w-full flex-wrap items-baseline gap-x-1 tabular-nums [overflow-wrap:anywhere]">
    <template v-if="Number.isFinite(amount)">
      <span v-if="direction" class="font-sans text-sm font-medium">{{ direction }}</span>
      <span class="font-mono">{{ amount < 0 ? '−' : ledger && amount > 0 ? '+' : '' }}¥{{ formatMoney(Math.abs(amount), locale) }}</span>
    </template>
    <template v-else>—</template>
  </span>
</template>
