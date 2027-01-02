<script setup lang="ts">
import { ref, computed, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import type { MonitoringHistory } from '@/api/agent-monitoring'
import { metricAverage, metricPath, monitoringValue } from '@/utils/monitoringReadings'

const props = defineProps<{ trend: MonitoringHistory; metric: string; label: string; showChart?: boolean }>()
const { t, locale } = useI18n()
const selected = ref<number>()
const max = computed(() => props.trend.buckets.length - 1)
const index = computed(() => selected.value ?? max.value)
const bucket = computed(() => props.trend.buckets[index.value])
const chart = computed(() => metricPath(props.trend, props.metric))
const value = computed(() => {
  const avg = metricAverage(bucket.value, props.metric)
  return avg === undefined ? t('instanceUX.missing') : monitoringValue(avg, props.metric, locale.value)
})
const period = computed(() => bucket.value
  ? [bucket.value.from, bucket.value.to].map(date => new Date(date).toLocaleString(locale.value)).join(' – ')
  : '—')
watch(() => [props.trend, props.metric], () => { selected.value = undefined })
</script>

<template>
  <div class="min-w-0 space-y-1 text-sm tabular-nums">
    <svg v-if="showChart && chart.path" aria-hidden="true" class="h-24 w-full border-b border-l border-themed" viewBox="0 0 300 64" preserveAspectRatio="none">
      <path :d="chart.path" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" vector-effect="non-scaling-stroke" />
    </svg>
    <p class="monitoring-reading-value">{{ index === max ? t('instanceUX.historyReading') : t('instance.monitoring.average') }} · <strong>{{ value }}</strong></p>
    <p class="monitoring-reading-period text-xs text-themed-muted">{{ period }}</p>
    <p v-if="showChart" class="text-xs text-themed-muted">{{ t('instanceUX.resolution', { sec: trend.resolutionSeconds }) }}</p>
    <input
      v-if="max > 0"
      type="range"
      min="0"
      :max="max"
      step="1"
      :value="index"
      :aria-label="t('instanceUX.chooseReading', { metric: label })"
      :aria-valuetext="period + ' · ' + value"
      class="monitoring-range block min-h-9 w-full cursor-pointer"
      @input="selected = ($event.target as HTMLInputElement).valueAsNumber"
    />
    <p v-if="chart.gaps" class="text-xs text-amber-700 dark:text-amber-300">{{ t('instanceUX.historyGaps') }}</p>
  </div>
</template>

<style scoped>
.monitoring-reading-value {
  color: var(--foreground);
  line-height: 1.4;
}
.monitoring-reading-period {
  line-height: 1.35;
}
.monitoring-range {
  height: 1.5rem;
  accent-color: var(--primary);
}
</style>
