import type { MonitoringHistory } from '@/api/agent-monitoring'

type Bucket = MonitoringHistory['buckets'][number]

export function metricAverage(bucket: Bucket | undefined, key: string): number | undefined {
  const stats = bucket?.metrics[key]
  if (!stats || stats.count === 0 || stats.coverage === 0 || !Number.isFinite(stats.avg)) return undefined
  return stats.avg
}

export function metricPath(trend: MonitoringHistory, key: string) {
  const from = Date.parse(trend.from)
  const duration = Math.max(1, Date.parse(trend.to) - from)
  const points = trend.buckets.flatMap(bucket => {
    const avg = metricAverage(bucket, key)
    if (avg === undefined) return []
    return [{ from: Date.parse(bucket.from), to: Date.parse(bucket.to), avg }]
  })
  const max = Math.max(0, ...points.map(point => point.avg))
  const scaleMax = key.endsWith('Percent') ? Math.max(100, max) : max || 1
  let previousEnd = -Infinity
  let gaps = points.length < trend.buckets.length
  const path = points.map(point => {
    const x = 2 + ((point.from + point.to) / 2 - from) / duration * 296
    const y = 62 - point.avg / scaleMax * 60
    if (previousEnd !== -Infinity && point.from > previousEnd) gaps = true
    const command = point.from > previousEnd ? `M${x} ${y}h0.01` : `L${x} ${y}`
    previousEnd = point.to
    return command
  }).join(' ')
  return { scaleMax, gaps, path }
}

export function monitoringValue(value: number | null | undefined, metric: string, locale: string): string {
  if (typeof value !== 'number' || !Number.isFinite(value)) return '—'
  const number = new Intl.NumberFormat(locale, { maximumFractionDigits: 2 })
  if (metric.endsWith('Percent')) return `${number.format(value)}%`
  const units = ['B', 'KiB', 'MiB', 'GiB', 'TiB']
  let unit = 0
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024
    unit++
  }
  return `${number.format(value)} ${units[unit]}${metric.endsWith('PerSecond') ? '/s' : ''}`
}
