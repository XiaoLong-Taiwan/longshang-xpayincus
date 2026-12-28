import { computed, ref, watch } from 'vue'
import { defineStore } from 'pinia'
import { useAuthStore } from './auth'
import { publicPlanKey, type ComparedPlan, type PublicPackage, type PublicPackagePlan } from '@/utils/publicCatalog'

export const useCatalogComparison = defineStore('catalogComparison', () => {
  const auth = useAuthStore()
  const storageKey = computed(() => `catalog:plans:${auth.isAuthenticated ? auth.user?.id ?? 'pending' : 'guest'}`)
  const keys = ref<string[]>([])
  const plans = ref<ComparedPlan[]>([])
  const remember = ref(false)
  const storageAvailable = ref(true)

  // Only public identifiers can be retained. Prices and stock always come
  // from a fresh list response, including after returning to this tab.
  try {
    const saved = sessionStorage.getItem(storageKey.value)
    if (saved) {
      const list: unknown = JSON.parse(saved)
      if (Array.isArray(list)) {
        keys.value = [...new Set(list.filter(key => typeof key === 'string' && /^(official|market):\d+:\d+$/.test(key)))].slice(0, 4)
        remember.value = !!keys.value.length
      }
    }
  } catch {
    storageAvailable.value = false
  }

  function clear() {
    keys.value = []
    plans.value = []
    remember.value = false
  }

  watch(storageKey, (_, previous) => {
    clear()
    try { sessionStorage.removeItem(previous) } catch { storageAvailable.value = false }
  }, { flush: 'sync' })

  watch([keys, remember], () => {
    try {
      if (remember.value && keys.value.length) sessionStorage.setItem(storageKey.value, JSON.stringify(keys.value))
      else sessionStorage.removeItem(storageKey.value)
    } catch {
      storageAvailable.value = false
      remember.value = false
    }
  })

  function refresh(packages: PublicPackage[], source: PublicPackage['sourceType'] | 'all') {
    const fresh: ComparedPlan[] = []
    const remaining: string[] = []
    for (const key of keys.value) {
      if (source !== 'all' && !key.startsWith(source + ':')) {
        const previous = plans.value.find(entry => entry.key === key)
        if (previous) fresh.push(previous)
        remaining.push(key)
        continue
      }
      const [, packageId, planId] = key.split(':')
      const pkg = packages.find(item => item.id === Number(packageId))
      const plan = pkg?.plans.find(item => item.id === Number(planId))
      if (pkg && plan && publicPlanKey(pkg, plan) === key) {
        fresh.push({ key, pkg, plan })
        remaining.push(key)
      }
    }
    keys.value = remaining
    plans.value = fresh
  }

  function add(pkg: PublicPackage, plan: PublicPackagePlan) {
    const key = publicPlanKey(pkg, plan)
    if (keys.value.length >= 4 || keys.value.includes(key)) return
    keys.value = [...keys.value, key]
    plans.value = [...plans.value, { key, pkg, plan }]
  }

  function remove(key: string) {
    keys.value = keys.value.filter(item => item !== key)
    plans.value = plans.value.filter(entry => entry.key !== key)
    if (!keys.value.length) clear()
  }

  return { keys, plans, remember, storageAvailable, clear, refresh, add, remove }
})
