<script setup lang="ts">
import { computed } from 'vue'
import { useI18n } from 'vue-i18n'
import { formatDate } from '@/utils/formatters'

const props = defineProps<{
  row: {
    id: number
    status: string
    createdAt: string
    processedAt?: string | null
    refundedAt?: string | null
    rejectReason?: string | null
    failureReason?: string | null
  }
  hasProof?: boolean
}>()
const { t, locale } = useI18n()
const failed = computed(() => ['rejected', 'failed'].includes(props.row.status))
const history = computed(() => {
  const steps = [t('billingUX.submitted')]
  if (['approved', 'processing', 'paid', 'failed'].includes(props.row.status)) steps.push(t('billingUX.approved'))
  if (['processing', 'paid', 'failed'].includes(props.row.status)) steps.push(t('billingUX.w_processing'))
  return steps
})
</script>

<template>
  <div class="space-y-1 text-sm [overflow-wrap:anywhere]">
    <p class="font-mono">{{ t('billingUX.withdrawalId', { id: row.id }) }}</p>
    <strong :class="failed ? 'text-rose-600 dark:text-rose-400' : ['paid','completed'].includes(row.status) ? 'text-green-700 dark:text-green-400' : 'text-amber-700 dark:text-amber-300'">
      {{ t(`billingUX.w_${row.status}`) }}
    </strong>
    <details>
      <summary class="cursor-pointer py-1">{{ t('billingUX.withdrawalStatus') }}</summary>
      <ol class="border-l border-themed pl-3 text-themed-muted">
        <li>{{ history[0] }} · {{ formatDate(row.createdAt, locale) }}</li>
        <li v-for="step in history.slice(1, ['approved', 'processing'].includes(row.status) ? -1 : undefined)" :key="step">{{ step }}</li>
        <li v-if="row.status !== 'pending'" aria-current="step">
          {{ t(`billingUX.w_${row.status}`) }}<template v-if="row.processedAt"> · {{ formatDate(row.processedAt, locale) }}</template>
        </li>
        <li v-if="row.refundedAt">{{ t('billingUX.refundAt', { time: formatDate(row.refundedAt, locale) }) }}</li>
      </ol>
      <p v-if="hasProof">{{ t('billingUX.paymentProof') }}</p>
      <slot />
    </details>
    <p v-if="row.failureReason || row.rejectReason" class="text-rose-600 dark:text-rose-400">{{ row.failureReason || row.rejectReason }}</p>
    <slot v-if="failed" name="help" />
  </div>
</template>
