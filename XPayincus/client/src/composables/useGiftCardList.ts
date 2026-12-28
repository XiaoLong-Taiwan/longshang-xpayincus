import { computed, onBeforeUnmount, ref, shallowRef, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import type { GiftCardListResponse, GiftCardStatus } from '@/types/api'
import { translateError } from '@/utils/errorHandler'
import { useAuthStore } from '@/stores/auth'
import { formatMoney } from '@/utils/formatters'

interface GiftCardQuery {
  page: number
  pageSize: number
  status?: GiftCardStatus
}

export function useGiftCardList<T extends GiftCardListResponse>(
  fetchPage: (query: GiftCardQuery) => Promise<T>,
  clearSelection: () => void,
  clearCodes: () => void
) {
  const { t, locale } = useI18n()
  const pageSize = 20
  const page = ref(1)
  const loading = ref(true)
  const loadError = ref('')
  const data = shallowRef<T>()
  const statusFilter = ref<GiftCardStatus | ''>('')
  const statusOptions = computed(() => [
    { value: '', label: t('giftCards.status.all') },
    { value: 'active', label: t('giftCards.status.active') },
    { value: 'used', label: t('giftCards.status.used') },
    { value: 'disabled', label: t('giftCards.status.disabled') },
    { value: 'expired', label: t('giftCards.status.expired') }
  ])
  const records = computed(() => data.value?.records ?? [])
  const total = computed(() => data.value?.total ?? 0)
  let requestId = 0

  const auth = useAuthStore()
  const revision = ref(0)
  function purge() {
    revision.value++
    requestId++
    clearSelection()
    clearCodes()
    data.value = undefined
    loading.value = false
  }

  function restore(event: PageTransitionEvent) {
    if (event.persisted && auth.isAuthenticated) void changePage(1)
  }
  watch(() => auth.user?.id, (id, previous) => {
    if (id !== previous && previous != null) {
      purge()
      if (id) void changePage(1)
    }
  }, { flush: 'sync' })
  function checkSession(event: StorageEvent) {
    if (event.key === 'token' || event.key === null) purge()
  }
  window.addEventListener('storage', checkSession)
  window.addEventListener('pagehide', purge)
  window.addEventListener('pageshow', restore)
  onBeforeUnmount(() => {
    window.removeEventListener('storage', checkSession)
    window.removeEventListener('pagehide', purge)
    window.removeEventListener('pageshow', restore)
    purge()
  })

  async function changePage(nextPage: number): Promise<void> {
    const current = ++requestId
    page.value = nextPage
    loading.value = true
    loadError.value = ''
    // Never leave revealed codes or a selection from an earlier page on screen.
    data.value = undefined
    clearSelection()
    try {
      const response = await fetchPage({ page: nextPage, pageSize, status: statusFilter.value || undefined })
      if (current !== requestId) return
      const lastPage = Math.max(1, Math.ceil(response.total / pageSize))
      if (nextPage > lastPage) return changePage(lastPage)
      data.value = response
    } catch (error) {
      if (current === requestId) loadError.value = translateError(error)
    } finally {
      if (current === requestId) loading.value = false
    }
  }

  function statusClass(status: GiftCardStatus): string {
    return {
      active: 'text-green-600 dark:text-green-400',
      used: 'text-themed-muted',
      disabled: 'text-themed-faint',
      expired: 'text-rose-600 dark:text-rose-400'
    }[status]
  }

  return {
    revision, data, records, total, page, pageSize, loading, loadError, statusOptions, statusFilter, changePage, statusClass,
    reload: () => changePage(page.value),
    statusLabel: (status: GiftCardStatus) => t(`giftCards.status.${status}`),
    formatMoney: (value: number) => `¥${formatMoney(value, locale.value)}`
  }
}
