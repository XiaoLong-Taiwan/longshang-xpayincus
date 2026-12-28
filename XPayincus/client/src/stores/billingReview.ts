import { defineStore } from 'pinia'
import { shallowRef, watch } from 'vue'
import type { FinancialReconciliationStatus } from '@/api/admin'
import { useAuthStore } from '@/stores/auth'

interface BillingReturn {
  path: string
  date?: string
  page: number
  drafts: Record<number, { note: string; status: FinancialReconciliationStatus }>
  recordPage: number
  recordSize: number
  rechargePage: number
  rechargeSize: number
  rechargeFilter: string
}

// Keep unsent notes only in this admin session. Neither the URL nor browser storage carries drafts.
export const useBillingReview = defineStore('billingReview', () => {
  const auth = useAuthStore()
  const origin = shallowRef<BillingReturn>()
  watch([() => auth.user?.id, () => auth.isAuthenticated], () => { origin.value = undefined }, { flush: 'sync' })
  return { origin }
})
