import type { Instance } from '@/types/api'
import { getStatusInfo } from './formatters'

const statusLabels = new Set(['running', 'stopped', 'starting', 'stopping', 'restarting', 'creating', 'error', 'suspended'])

/** Keep missing or unrecognised states distinct from an explicit shutdown. */
export function instancePowerStatus(status: string | undefined, t: (key: string) => string, waiting = false) {
  const current = status?.toLowerCase() || ''
  if (waiting) return { class: 'badge-warning', dot: 'bg-amber-500', label: t('instanceUX.pending') }
  if (statusLabels.has(current)) return getStatusInfo(current, t)
  return { class: 'badge-default', dot: 'bg-gray-500', label: current === 'offline' ? t('instanceUX.offline') : t('instanceUX.unknown') }
}

/** Fail closed on missing, duplicate or unsolicited rows in a billing preview. */
export function verifiedPreview<T extends { id: number }>(requested: number[], rows: T[]): boolean {
  const remaining = new Set(requested)
  return remaining.size === requested.length && rows.every(row => remaining.delete(row.id)) && remaining.size === 0
}

/** Billing routes accept at most 100 unique instance IDs per preview or operation. */
export function billingGroups(ids: number[]) {
  const groups: number[][] = []
  for (let index = 0; index < ids.length; index += 100) groups.push(ids.slice(index, index + 100))
  return groups
}

interface BatchResponseRow {
  id: number
  success: boolean
  skipped?: boolean
  reason?: string
}

export function billingOutcomes(ids: number[], results: BatchResponseRow[] | undefined) {
  const verified = Array.isArray(results) && verifiedPreview(ids, results)
  return ids.map(id => {
    const row = verified ? results.find(entry => entry.id === id) : undefined
    const status = !row || typeof row.success !== 'boolean' ? 'unknown'
      : row.skipped ? 'skipped' : row.success ? 'succeeded' : 'failed'
    return { id, status, reason: row?.reason } as const
  })
}

interface AddressAliases {
  nat_public_ip?: string | null
  natPublicIp?: string | null
  host_ipv6_address?: string | null
  hostIpv6Address?: string | null
  host_ip_address?: string | null
  hostIpAddress?: string | null
  ip_address?: string | null
}

export function publicIPv4(instance: Instance & AddressAliases) {
  const host = typeof instance.host === 'object' ? instance.host as AddressAliases | null : null
  const publicAddress = instance.nat_public_ip ?? instance.natPublicIp ?? host?.nat_public_ip
  const isNat = ['nat', 'nat_ipv6', 'nat_ipv6_nat', 'ipv6_nat', 'ipv6_only'].includes(instance.network_mode || '')
  if (typeof publicAddress === 'string' && publicAddress) return publicAddress
  return isNat ? null : instance.ipv4 || null
}

export function publicIPv6(instance: Instance & AddressAliases) {
  const host = typeof instance.host === 'object' ? instance.host as AddressAliases | null : null
  const hostIpv6 = instance.host_ipv6_address ?? instance.hostIpv6Address ?? instance.host_ip_address ?? instance.hostIpAddress ?? host?.ip_address
  const isSharedIpv6 = ['nat_ipv6_nat', 'ipv6_nat'].includes(instance.network_mode || '')
  const address = isSharedIpv6 && typeof hostIpv6 === 'string' && hostIpv6.includes(':') ? hostIpv6 : instance.ipv6
  return typeof address === 'string' && address.includes(':') ? address : null
}
