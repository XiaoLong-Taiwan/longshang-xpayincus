import { watch, type Ref } from 'vue'
import { useRoute, useRouter, type LocationQuery } from 'vue-router'
import { billingTypes, rechargeStatuses } from '@/utils/orderStatus'

interface OrderFilters {
  page: Ref<number>
  type: Ref<string>
  status: Ref<string>
  createdFrom: Ref<string>
  createdTo: Ref<string>
  requestPage?: Ref<number>
  requestStatus?: Ref<string>
}

function validPage(input: unknown): number {
  return typeof input === 'string' && /^[1-9]\d{0,4}$/.test(input) ? Number(input) : 1
}

export function validOrderDate(input: unknown): string {
  if (typeof input !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(input)) return ''
  const date = new Date(input)
  return Number.isFinite(date.getTime()) && date.toISOString().startsWith(input) ? input : ''
}

function choice(input: unknown, values: string[], fallback = '') {
  return typeof input === 'string' && values.includes(input) ? input : fallback
}

// Explicitly allowlist shareable filters. Free text and account identifiers stay in memory.
export function useOrderQuery(fields: OrderFilters, reload: () => void) {
  const router = useRouter()
  const route = useRoute()
  const routeName = route.name
  function read(query: LocationQuery) {
    fields.type.value = choice(query.type, ['recharge', 'instance_billing'])
    fields.status.value = choice(query.status, fields.type.value === 'instance_billing' ? billingTypes : rechargeStatuses)
    fields.page.value = validPage(query.page)
    fields.createdFrom.value = validOrderDate(query.createdFrom)
    fields.createdTo.value = validOrderDate(query.createdTo)
    if (fields.requestPage) fields.requestPage.value = validPage(query.requestPage)
    if (fields.requestStatus) fields.requestStatus.value = choice(query.requestStatus, ['approved', 'pending', 'rejected', 'all'], 'pending').replace(/^all$/, '')
  }
  function publicFilters() {
    const query: Record<string, string> = {}
    if (fields.type.value) query.type = fields.type.value
    if (fields.status.value) query.status = fields.status.value
    if (fields.page.value > 1) query.page = String(fields.page.value)
    if (fields.createdFrom.value) query.createdFrom = fields.createdFrom.value
    if (fields.createdTo.value) query.createdTo = fields.createdTo.value
    if (fields.requestPage && fields.requestPage.value > 1) query.requestPage = String(fields.requestPage.value)
    if (fields.requestStatus && fields.requestStatus.value !== 'pending') query.requestStatus = fields.requestStatus.value || 'all'
    return query
  }
  function sync(replace = false) {
    if (route.name !== routeName) return
    const target = { path: route.path, query: publicFilters() }
    if (router.resolve(target).fullPath === route.fullPath) return
    void (replace ? router.replace(target) : router.push(target))
  }
  read(route.query)
  watch(() => route.query, query => {
    if (route.name !== routeName) return
    const previous = JSON.stringify(publicFilters())
    read(query)
    if (previous !== JSON.stringify(publicFilters())) reload()
  })
  return sync
}
