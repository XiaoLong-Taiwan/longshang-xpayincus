<script setup lang="ts">
import MonitoringReading from './MonitoringReading.vue'
import { metricAverage, monitoringValue } from '@/utils/monitoringReadings'
import { computed } from 'vue'
import { useI18n } from 'vue-i18n'
import { instanceMetrics, type InstanceHistory, type InstanceMetric, type MonitoringCounterStats } from '@/api/agent-monitoring'

const { t, locale } = useI18n()

const props = defineProps<{
  trend: InstanceHistory | null
  historyLoading: boolean
  historyError: { message: string; code?: string | null; status?: number | null } | null
  monitoringStatus: 'connecting' | 'connected' | 'reconnecting' | 'offline' | 'error'
  sampledAt?: string
  metrics?: Record<string, number | undefined>
}>()

const metricLabels: Record<InstanceMetric, string> = {
  cpuUsagePercent: 'instance.detail.info.cpu',
  memoryUsedBytes: 'instance.monitoring.memory',
  diskReadBytesPerSecond: 'instance.monitoring.diskRead',
  diskWriteBytesPerSecond: 'instance.monitoring.diskWrite',
  diskIOBytesPerSecond: 'instance.monitoring.diskIo',
  rxBytesPerSecond: 'instance.monitoring.rx',
  txBytesPerSecond: 'instance.monitoring.tx'
}
const counters = [
  { key: 'rxBytes', label: 'instance.monitoring.rxBytes' },
  { key: 'txBytes', label: 'instance.monitoring.txBytes' }
] as const
const timeFormat = computed(() => new Intl.DateTimeFormat(locale.value, { dateStyle: 'short', timeStyle: 'medium' }))
const liveStatusLabels = {
  connecting: 'instance.monitoring.connecting',
  connected: 'instance.monitoring.historyFresh',
  reconnecting: 'instance.monitoring.reconnecting',
  offline: 'instance.monitoring.historyOffline',
  error: 'instance.monitoring.error'
} as const
const liveStatusClasses = {
  connecting: 'text-themed-muted',
  connected: 'text-emerald-600 dark:text-emerald-400',
  reconnecting: 'text-amber-600 dark:text-amber-400',
  offline: 'text-amber-600 dark:text-amber-400',
  error: 'text-red-600 dark:text-red-400'
} as const

function formatBytes(value: number | undefined): string {
  return monitoringValue(value, 'bytes', locale.value)
}

function formatMetric(value: number | undefined, metric: InstanceMetric) {
  return monitoringValue(value, metric, locale.value)
}

function formatCounterDelta(counter: MonitoringCounterStats | undefined): string {
  return counter && counter.coverage > 0 ? formatBytes(counter.delta) : '—'
}

const charts = computed(() => {
  const trend = props.trend
  if (!trend) return []
  const from = Date.parse(trend.from)
  const duration = Math.max(1, Date.parse(trend.to) - from)
  return instanceMetrics.flatMap(key => {
    const points = trend.buckets.flatMap(bucket => {
      const avg = metricAverage(bucket, key)
      if (typeof avg !== 'number' || !Number.isFinite(avg)) return []
      return [{ from: Date.parse(bucket.from), to: Date.parse(bucket.to), avg }]
    })
    if (!points.length) return []
    const max = Math.max(0, ...points.map(point => point.avg))
    const scaleMax = key === 'cpuUsagePercent' ? Math.max(100, max) : max || 1
    let previousEnd = -Infinity
    const path = points.map(point => {
      const x = 2 + ((point.from + point.to) / 2 - from) / duration * 296
      const y = 62 - point.avg / scaleMax * 60
      const command = point.from > previousEnd ? `M${x} ${y}h0.01` : `L${x} ${y}`
      previousEnd = point.to
      return command
    }).join(' ')
    return [{ key, scaleMax, path }]
  })
})
</script>

<template>
  <section class="monitoring-panel card space-y-5 p-4 text-themed sm:p-5" :aria-label="t('instance.monitoring.historyTab')">
    <header class="monitoring-panel-header flex flex-wrap items-start justify-between gap-x-4 gap-y-3">
      <div class="min-w-0">
        <p class="monitoring-eyebrow">{{ t('instance.monitoring.historyTab') }}</p>
        <h2 class="monitoring-panel-title">{{ t('instance.monitoring.historyReference') }}</h2>
      </div>
      <p class="monitoring-status flex flex-wrap items-center gap-x-2 text-xs">
        <span class="inline-flex items-center gap-1.5 font-medium" :class="liveStatusClasses[monitoringStatus]" role="status">
          <span class="h-1.5 w-1.5 rounded-full bg-current" aria-hidden="true" />
          {{ t(liveStatusLabels[monitoringStatus]) }}
        </span>
        <time v-if="monitoringStatus === 'connected' && sampledAt" :datetime="sampledAt" class="text-themed-muted tabular-nums">
          {{ timeFormat.format(new Date(sampledAt)) }}
        </time>
      </p>
    </header>

    <dl v-if="monitoringStatus === 'connected' && metrics" class="monitoring-live-grid grid grid-cols-2 gap-2.5 text-sm sm:grid-cols-3 xl:grid-cols-4">
      <div v-for="metric in instanceMetrics" :key="metric" class="monitoring-live-card">
        <dt class="text-themed-muted">{{ t(metricLabels[metric]) }}</dt>
        <dd class="mt-1 font-semibold tabular-nums">{{ formatMetric(metrics[metric], metric) }}</dd>
      </div>
    </dl>
    <div :aria-busy="historyLoading" class="space-y-3">
      <p v-if="historyLoading" role="status" class="text-sm text-themed-muted">{{ t('instance.monitoring.loading') }}</p>
      <p v-else-if="historyError" role="alert" class="text-sm text-red-600 dark:text-red-400">
        {{ t('instance.monitoring.historyLoadFailed') }}<span v-if="historyError.code">（{{ historyError.code }}）</span>
      </p>
      <template v-else-if="trend">
        <div class="monitoring-range-bar flex flex-wrap items-center justify-between gap-x-4 gap-y-2 text-xs">
          <p class="min-w-0 tabular-nums text-themed-muted">
            <span class="monitoring-range-label">{{ t('instance.monitoring.historyTab') }}</span>
            <time :datetime="trend.from">{{ timeFormat.format(new Date(trend.from)) }}</time>
            <span aria-hidden="true">–</span>
            <time :datetime="trend.to">{{ timeFormat.format(new Date(trend.to)) }}</time>
          </p>
          <div class="flex flex-wrap items-center gap-x-3 gap-y-1 text-themed-muted">
            <p>{{ t('instanceUX.resolution', { sec: trend.resolutionSeconds }) }}</p>
            <p v-if="trend.incomplete || trend.capacityTruncated || trend.bucketsTruncated" class="monitoring-incomplete text-amber-600 dark:text-amber-400">
              {{ t('instance.monitoring.incomplete') }}
            </p>
          </div>
        </div>

        <div v-if="charts.length" class="monitoring-chart-grid grid gap-3 sm:grid-cols-2 2xl:grid-cols-4">
          <figure v-for="chart in charts" :key="chart.key" class="monitoring-chart-card min-w-0 space-y-3 rounded-xl border border-themed p-3">
            <figcaption class="flex flex-wrap items-start justify-between gap-x-3 gap-y-1">
              <span class="flex min-w-0 items-center gap-2 text-sm font-semibold">
                <span class="monitoring-chart-dot" aria-hidden="true" />
                <span class="truncate">{{ t(metricLabels[chart.key]) }}</span>
              </span>
              <span class="monitoring-chart-average text-xs text-themed-muted tabular-nums">
                {{ t('instance.monitoring.average') }} {{ formatMetric(trend.summary[chart.key]?.avg, chart.key) }}
              </span>
            </figcaption>
            <div class="monitoring-chart-area flex items-stretch gap-2" aria-hidden="true">
              <div class="flex shrink-0 flex-col justify-between py-0.5 text-[11px] text-themed-muted tabular-nums">
                <span>{{ formatMetric(chart.scaleMax, chart.key) }}</span>
                <span>{{ formatMetric(chart.scaleMax / 2, chart.key) }}</span>
                <span>{{ formatMetric(0, chart.key) }}</span>
              </div>
              <svg class="monitoring-chart-svg h-24 min-w-0 flex-1" viewBox="0 0 300 64" preserveAspectRatio="none">
                <g class="monitoring-chart-grid" stroke-width=".6">
                  <line v-for="y in [2, 32, 62]" :key="y" x1="2" :y1="y" x2="298" :y2="y" />
                </g>
                <path class="monitoring-chart-path" :d="chart.path" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" vector-effect="non-scaling-stroke" />
              </svg>
            </div>
            <MonitoringReading class="monitoring-reading" :trend="trend" :metric="chart.key" :label="t(metricLabels[chart.key])" />
          </figure>
        </div>
        <p v-else class="text-sm text-themed-muted">{{ t('instance.monitoring.empty') }}</p>

        <dl v-if="counters.some(counter => trend?.summaryCounters[counter.key])" class="monitoring-counters flex flex-wrap gap-2 text-xs">
          <div v-for="counter in counters" :key="counter.key" class="flex items-baseline gap-2">
            <dt class="text-themed-muted">{{ t(counter.label) }}</dt>
            <dd class="tabular-nums">{{ formatCounterDelta(trend.summaryCounters[counter.key]) }}</dd>
          </div>
        </dl>
      </template>
      <p v-else class="text-sm text-themed-muted">{{ t('instance.monitoring.empty') }}</p>
    </div>
  </section>
</template>

<style scoped>
.monitoring-panel {
  background: color-mix(in srgb, var(--card) 96%, var(--muted));
}
.monitoring-panel-header {
  padding-bottom: .25rem;
  border-bottom: 1px solid color-mix(in srgb, var(--border) 72%, transparent);
}
.monitoring-eyebrow {
  color: var(--primary);
  font-size: .6875rem;
  font-weight: 700;
  letter-spacing: .1em;
  line-height: 1.25;
  text-transform: uppercase;
}
.monitoring-panel-title {
  margin-top: .25rem;
  font-size: 1rem;
  font-weight: 650;
  letter-spacing: -.01em;
}
.monitoring-status {
  min-height: 2rem;
  padding: .375rem .625rem;
  border: 1px solid color-mix(in srgb, var(--border) 78%, transparent);
  border-radius: 999px;
  background: color-mix(in srgb, var(--muted) 48%, transparent);
}
.monitoring-live-card {
  position: relative;
  min-width: 0;
  overflow: hidden;
  padding: .75rem .875rem;
  border: 1px solid color-mix(in srgb, var(--border) 82%, transparent);
  border-radius: .75rem;
  background: color-mix(in srgb, var(--muted) 36%, var(--card));
}
.monitoring-live-card::before {
  position: absolute;
  inset: 0 auto 0 0;
  width: .1875rem;
  background: var(--primary);
  content: '';
}
.monitoring-live-card dt,
.monitoring-live-card dd {
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}
.monitoring-range-bar {
  padding: .625rem .75rem;
  border: 1px solid color-mix(in srgb, var(--border) 72%, transparent);
  border-radius: .75rem;
  background: color-mix(in srgb, var(--muted) 24%, transparent);
}
.monitoring-range-label {
  margin-right: .5rem;
  color: var(--foreground);
  font-weight: 600;
}
.monitoring-incomplete {
  font-weight: 600;
}
.monitoring-chart-card {
  background: color-mix(in srgb, var(--card) 92%, var(--muted));
  transition: border-color .18s ease, box-shadow .18s ease, transform .18s ease;
}
.monitoring-chart-card:hover {
  border-color: color-mix(in srgb, var(--primary) 45%, var(--border));
  box-shadow: 0 8px 20px color-mix(in srgb, var(--foreground) 8%, transparent);
  transform: translateY(-1px);
}
.monitoring-chart-dot {
  width: .5rem;
  height: .5rem;
  flex: 0 0 .5rem;
  border-radius: 999px;
  background: var(--primary);
  box-shadow: 0 0 0 .2rem color-mix(in srgb, var(--primary) 14%, transparent);
}
.monitoring-chart-average {
  white-space: nowrap;
}
.monitoring-chart-area {
  min-height: 6rem;
}
.monitoring-chart-svg {
  display: block;
  overflow: visible;
  border: 1px solid color-mix(in srgb, var(--border) 72%, transparent);
  border-radius: .625rem;
  background: color-mix(in srgb, var(--muted) 18%, transparent);
}
.monitoring-chart-grid line {
  stroke: var(--border);
  stroke-dasharray: 2 3;
  stroke-opacity: .7;
}
.monitoring-chart-path {
  color: var(--primary);
}
.monitoring-reading {
  padding-top: .25rem;
  border-top: 1px solid color-mix(in srgb, var(--border) 62%, transparent);
}
.monitoring-counters {
  padding-top: .25rem;
}
.monitoring-counters > div {
  padding: .5rem .75rem;
  border: 1px solid color-mix(in srgb, var(--border) 72%, transparent);
  border-radius: 999px;
  background: color-mix(in srgb, var(--muted) 28%, transparent);
}
@media (prefers-reduced-motion: reduce) {
  .monitoring-chart-card { transition: none; }
  .monitoring-chart-card:hover { transform: none; }
}
</style>
