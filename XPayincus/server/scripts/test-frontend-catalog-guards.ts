import assert from 'node:assert/strict'
import {
  availablePublicRegions, catalogCandidates, catalogFilterQuery, getStartingMonthlyPrice,
  parseCatalogFilters, publicAmount, publicMonthlyPrice, publicPlanKey, stockLocation,
  type PublicPackage, type PublicPackagePlan
} from '../../client/src/utils/publicCatalog.js'

function plan(id: number, cpu: number, price: number, soldOut = false): PublicPackagePlan {
  return {
    id, name: 'Plan ' + id, description: null, cpu, price: String(price),
    memory: 2048, disk: 10240, portLimit: 8, snapshotLimit: 0, backupLimit: 0,
    swapSize: 0, trafficLimit: '1073741824', trafficLimitSpeed: '1Mbit',
    billingCycle: 12, setupFee: 500, slaGuarantee: null, isSoldOut: soldOut, monthlyPrice: price / 12
  }
}

function product(id: number, plans: PublicPackagePlan[], soldOut = false): PublicPackage {
  return {
    id, name: 'Package ' + id, description: null, cpu_max: 800, memory_max: 8192,
    disk_max: 40960, monthly_traffic_limit: null, network_mode: 'nat', instance_type: 'vm',
    host_ids: [1, 2], privileged: 0, nested: 0, sourceType: 'official',
    soldOut, isPaid: plans.length > 0, plans
  }
}

const products = [
  product(1, [plan(1, 100, 1200), plan(2, 400, 24000), plan(3, 400, 10000), plan(4, 400, 2000, true)]),
  product(2, [plan(5, 400, 6000)]),
  product(3, [plan(6, 100, 1000), plan(7, 400, 4000, true)]),
  product(4, [plan(8, 400, 5000)], true)
]
const query = { minCpu: '400', minRam: '1024', minDisk: '10240', maxPrice: '20.05', type: 'vm' }
const { filters, invalid } = parseCatalogFilters(query)
assert.equal(invalid, false)
assert.deepEqual(catalogFilterQuery(filters), query)
const matching = catalogCandidates(products, filters)
assert.deepEqual(matching.map(pkg => pkg.id), [2, 1, 3, 4], 'available packages sort by the cheapest matching plan')
assert.deepEqual(matching[1].plans.map(item => item.id), [3, 2, 4])
assert.equal(publicPlanKey(matching[1], matching[1].plans[0]), 'official:1:3')
assert.equal(getStartingMonthlyPrice(matching[1]), 10000 / 12)
assert.equal(matching[2].soldOut, true)
assert.equal(matching[3].soldOut, true)
assert.equal(products[0].plans[0].id, 1, 'filtering must not change the shared catalog')
assert.deepEqual(catalogCandidates(products, { ...filters, stock: true }).map(pkg => pkg.id), [2, 1])
assert.deepEqual(catalogCandidates(products, { ...filters, maxPrice: 5, stock: true }).map(pkg => pkg.id), [2])
assert.equal(catalogCandidates(products, { ...filters, maxPrice: 0 }).length, 0)
assert.equal(catalogCandidates(products, { ...filters, type: 'container' }).length, 0)
assert.equal(catalogCandidates([product(5, [])], { ...filters, maxPrice: 0 }).length, 1)
for (const count of [0, 1, 4]) {
  const stock = products.map((pkg, index) => product(pkg.id, [plan(index, 100, 1000)], index >= count))
  const available = catalogCandidates(stock, parseCatalogFilters({ stock: '1' }).filters)
  assert.equal(available.length, count)
}
for (const input of [{ minRam: '-1' }, { minDisk: '2.2' }, { minCpu: ['400', '1'] }, { maxPrice: '0.005' }, { type: 'all' }, { stock: 'yes' }]) {
  assert.equal(parseCatalogFilters(input).invalid, true)
}
assert.deepEqual(catalogFilterQuery(parseCatalogFilters().filters), {})
assert.deepEqual(catalogFilterQuery(parseCatalogFilters({ maxPrice: '0', stock: '1' }).filters), { maxPrice: '0', stock: '1' })
assert.equal(publicAmount('0'), 0)
assert.equal(publicAmount('12.50'), 12.5)
for (const input of [null, undefined, '', NaN, -1, 'not a price']) assert.equal(publicAmount(input), null)
assert.equal(publicMonthlyPrice({ ...plan(9, 400, 10000), billingCycle: 0 }), null)
assert.equal(getStartingMonthlyPrice({ isPaid: true, plans: [] }), null)
assert.equal(getStartingMonthlyPrice({ isPaid: false, plans: [] }), 0)

const regions = [
  { code: 'TW', name: 'Taipei', packageIds: [1, 2], hostCount: 2 },
  { code: 'TW', name: 'Taipei', packageIds: [1], hostCount: 1 },
  { code: 'US', name: 'Dallas', packageIds: [3, 4], hostCount: 2 },
  { code: 'UNKNOWN', name: 'Unknown', packageIds: [1], hostCount: 1 }
]
assert.deepEqual(availablePublicRegions(regions, matching).map(region => region.code), ['TW'])
assert.equal(availablePublicRegions(regions, []).length, 0)
assert.equal(stockLocation(products[0], regions, 'TW'), 'Taipei')
assert.equal(stockLocation(products[0], regions, 'US'), null)
assert.equal(stockLocation(products[0], regions, null), '')
console.log('frontend public catalog guard tests passed')
