export type PackageSource = 'official' | 'market' | `zone:${number}`
export type PackageSourceRequest = {
  source: 'official' | 'market' | 'zone'
  zoneId?: number
}

export interface PublicPackagePlan {
  id: number
  name: string
  description: string | null
  cpu: number
  memory: number
  disk: number
  portLimit: number
  snapshotLimit: number
  backupLimit: number
  swapSize: number
  trafficLimit: string | null
  trafficLimitSpeed: string
  price: number | string
  billingCycle: number
  setupFee: number
  slaGuarantee: number | null
  isSoldOut: boolean
  monthlyPrice: number
}


export interface PublicPackage {
  id: number
  name: string
  description: string | null
  cpu_max: number
  memory_max: number
  disk_max: number
  monthly_traffic_limit: string | null
  network_mode: string
  instance_type: string
  host_ids: number[]
  privileged: number
  nested: number
  sourceType: 'official' | 'market'
  soldOut: boolean
  isPaid: boolean
  plans: PublicPackagePlan[]
}

export interface PublicRegion {
  code: string
  name: string
  packageIds: number[]
  hostCount: number
}

function getQueryString(value: unknown): string | undefined {
  if (Array.isArray(value)) {
    return typeof value[0] === 'string' ? value[0] : undefined
  }
  return typeof value === 'string' ? value : undefined
}

export function normalizePackageSourceQuery(value: unknown, zoneIdValue?: unknown): PackageSource {
  const query = getQueryString(value)
  if (query === 'market') return 'market'
  if (query === 'zone') {
    const zoneId = parsePackageIdQuery(zoneIdValue)
    return zoneId ? `zone:${zoneId}` : 'official'
  }
  if (query?.startsWith('zone:')) {
    const zoneId = Number(query.slice('zone:'.length))
    return Number.isInteger(zoneId) && zoneId > 0 ? `zone:${zoneId}` : 'official'
  }
  return 'official'
}

export function toPackageSourceRequest(source: PackageSource): PackageSourceRequest {
  if (source.startsWith('zone:')) {
    const zoneId = Number(source.slice('zone:'.length))
    return { source: 'zone', zoneId }
  }
  return { source: source === 'market' ? 'market' : 'official' }
}

export function parsePackageIdQuery(value: unknown): number | null {
  const query = getQueryString(value)
  if (!query) {
    return null
  }

  const parsed = Number(query)
  return Number.isInteger(parsed) && parsed > 0 ? parsed : null
}

export function parseTextQuery(value: unknown): string {
  return getQueryString(value)?.trim() || ''
}

export function formatPublicTraffic(bytes: string | null, unlimitedLabel: string): string {
  if (!bytes || bytes === '0') {
    return unlimitedLabel
  }

  const value = BigInt(bytes)
  const tb = BigInt(1024 * 1024 * 1024 * 1024)
  const gb = BigInt(1024 * 1024 * 1024)

  if (value >= tb) {
    return `${(Number(value) / (1024 * 1024 * 1024 * 1024)).toFixed(1)} TB`
  }

  if (value >= gb) {
    return `${(Number(value) / (1024 * 1024 * 1024)).toFixed(0)} GB`
  }

  return `${(Number(value) / (1024 * 1024)).toFixed(0)} MB`
}

export function formatPublicPrice(cents: number): string {
  return (cents / 100).toFixed(2)
}

// The public API serialises Prisma Decimal amounts as strings, in cents.
export function publicAmount(value: unknown): number | null {
  if (typeof value !== 'number' && (typeof value !== 'string' || !/^\d+(\.\d+)?$/.test(value))) return null
  const amount = Number(value)
  return Number.isFinite(amount) && amount >= 0 ? amount : null
}

export function publicMonthlyPrice(plan: PublicPackagePlan): number | null {
  return publicAmount(plan.price) === null || !(plan.billingCycle > 0)
    ? null
    : publicAmount(plan.monthlyPrice)
}

export function getStartingMonthlyPrice(pkg: Pick<PublicPackage, 'isPaid' | 'plans'>): number | null {
  if (!pkg.isPaid) return 0
  const available = pkg.plans.filter(plan => !plan.isSoldOut)
  const prices = (available.length ? available : pkg.plans)
    .map(publicMonthlyPrice).filter((amount): amount is number => amount !== null)
  return prices.length ? Math.min(...prices) : null
}

export interface CatalogFilters {
  minCpu: number | ''
  minRam: number | ''
  minDisk: number | ''
  maxPrice: number | ''
  type: 'vm' | 'container' | ''
  stock: boolean
}

export function parseCatalogFilters(query: Record<string, unknown> = {}) {
  let invalid = false
  function numeric(raw: unknown, money = false): number | '' {
    if (raw === undefined || raw === '') return ''
    const text = String(raw)
    const allowed = money ? /^\d+(\.\d{1,2})?$/ : /^\d+$/
    if ((typeof raw === 'number' || typeof raw === 'string') && allowed.test(text)
      && Number(text) <= (money ? 999999.99 : 2147483647)) return Number(text)
    invalid = true
    return ''
  }
  const type = query.type === 'vm' || query.type === 'container' ? query.type : ''
  if (query.type !== undefined && query.type !== type) invalid = true
  if (query.stock !== undefined && query.stock !== '1' && query.stock !== '0') invalid = true
  const filters: CatalogFilters = {
    minCpu: numeric(query.minCpu),
    minRam: numeric(query.minRam),
    minDisk: numeric(query.minDisk),
    maxPrice: numeric(query.maxPrice, true),
    type,
    stock: query.stock === '1'
  }
  return { filters, invalid }
}

export function catalogFilterQuery(filters: CatalogFilters): Record<string, string> {
  const query: Record<string, string> = {}
  for (const key of ['minCpu', 'minRam', 'minDisk', 'maxPrice', 'type'] as const) {
    if (filters[key] !== '') query[key] = String(filters[key])
  }
  if (filters.stock) query.stock = '1'
  return query
}

// Capacity is checked by the server per package. A plan can also be explicitly
// sold out. Always project the matching plans before choosing a price or ID.
export function catalogCandidates(packages: PublicPackage[], filters: CatalogFilters): PublicPackage[] {
  function matches(cpu: number, memory: number, disk: number, monthly: number | null) {
    return (filters.minCpu === '' || cpu >= filters.minCpu)
      && (filters.minRam === '' || memory >= filters.minRam)
      && (filters.minDisk === '' || disk >= filters.minDisk)
      && (filters.maxPrice === '' || (monthly !== null && monthly / 100 <= filters.maxPrice))
  }
  const results: PublicPackage[] = []
  for (const pkg of packages) {
    if (filters.type && filters.type !== pkg.instance_type) continue
    const plans = pkg.plans.filter(p => matches(p.cpu, p.memory, p.disk, publicMonthlyPrice(p)))
      .sort((a, b) => Number(a.isSoldOut) - Number(b.isSoldOut)
        || (publicMonthlyPrice(a) ?? Infinity) - (publicMonthlyPrice(b) ?? Infinity))
    if (pkg.plans.length && !plans.length) continue
    if (!pkg.plans.length && !matches(pkg.cpu_max, pkg.memory_max, pkg.disk_max, pkg.isPaid ? null : 0)) continue
    const soldOut = pkg.soldOut || (pkg.isPaid && plans.every(p => p.isSoldOut))
    if (filters.stock && soldOut) continue
    results.push({ ...pkg, soldOut, plans })
  }
  return results.sort((a, b) => Number(a.soldOut) - Number(b.soldOut)
    || (getStartingMonthlyPrice(a) ?? Infinity) - (getStartingMonthlyPrice(b) ?? Infinity)
    || a.name.localeCompare(b.name, 'zh'))
}

export function availablePublicRegions(regions: PublicRegion[], packages: PublicPackage[]) {
  const available = new Set(packages.filter(pkg => !pkg.soldOut).map(pkg => pkg.id))
  const codes = new Map<string, PublicRegion>()
  for (const region of regions) {
    const code = region.code.trim().toUpperCase()
    if (code && code !== 'UNKNOWN' && region.packageIds.some(id => available.has(id))) {
      codes.set(code, region)
    }
  }
  return [...codes.values()]
}

export function publicPlanKey(pkg: PublicPackage, plan: PublicPackagePlan) {
  return `${pkg.sourceType}:${pkg.id}:${plan.id}`
}

export interface ComparedPlan {
  key: string
  pkg: PublicPackage
  plan: PublicPackagePlan
}

// Subscription validation compares host.location. The public region code is
// for filtering only. Never silently widen a missing region to all locations.
export function stockLocation(pkg: PublicPackage, regions: PublicRegion[], code: string | null) {
  if (!code) return ''
  return regions.find(region => region.code === code && region.packageIds.includes(pkg.id))?.name.trim() || null
}
