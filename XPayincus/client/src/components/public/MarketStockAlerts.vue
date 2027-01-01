<script setup lang="ts">
import { computed, nextTick, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import { useRouter } from 'vue-router'
import api from '@/api'
import { useAuthStore } from '@/stores/auth'
import { useToast } from '@/stores/toast'
import { loginPath, marketPath } from '@/utils/app-paths'
import { stockLocation, type PublicPackage, type PublicPackagePlan, type PublicRegion } from '@/utils/publicCatalog'

type Subscription = Awaited<ReturnType<typeof api.packages.createStockSubscription>>['subscription']
interface Target {
  pkg: PublicPackage
  plan: PublicPackagePlan
  code: string | null
  location: string
}

const props = defineProps<{ regions: PublicRegion[]; selectedRegion: string | null }>()
const emit = defineEmits<{ details: [] }>()
const { t } = useI18n()
const auth = useAuthStore()
const router = useRouter()
const toast = useToast()
const subscriptions = ref<Subscription[]>([])
const expanded = ref(false)
const loading = ref(false)
const failed = ref(false)
const busy = ref(false)
const dialog = ref<HTMLDialogElement>()
const target = ref<Target | null>(null)
const account = computed(() => auth.isAuthenticated ? auth.user?.id : undefined)
let generation = 0

watch(account, () => {
  generation++
  subscriptions.value = []
  failed.value = loading.value = busy.value = expanded.value = false
  dialog.value?.close()
  if (account.value) void load()
}, { immediate: true })

async function load() {
  if (!account.value || loading.value) return
  const current = generation
  loading.value = true
  failed.value = false
  try {
    const response = await api.packages.getStockSubscriptions()
    if (current === generation) subscriptions.value = response.subscriptions.filter(item => item.active)
  } catch {
    if (current === generation) failed.value = true
  } finally {
    if (current === generation) loading.value = false
  }
}

function subscribed(pkg: PublicPackage, plan: PublicPackagePlan) {
  const location = stockLocation(pkg, props.regions, props.selectedRegion)
  return subscriptions.value.some(item => item.packageId === pkg.id && item.planId === plan.id && item.region === location)
}

function login(item: Target) {
  const redirect = router.resolve({
    path: marketPath(),
    query: { source: item.pkg.sourceType, package: item.pkg.id, plan: item.plan.id, region: item.code || undefined, notify: '1' }
  }).fullPath
  void router.push({ path: loginPath(), query: { redirect } })
}

async function open(pkg: PublicPackage, plan: PublicPackagePlan, fromLink = false) {
  const location = stockLocation(pkg, props.regions, props.selectedRegion)
  if (location === null) {
    toast.warning(t('catalogUX.expired'))
    return
  }
  const item = { pkg, plan, location, code: props.selectedRegion }
  if (!fromLink && !auth.isAuthenticated) {
    login(item)
    return
  }
  target.value = item
  await nextTick()
  dialog.value?.showModal()
}

async function confirm(item: Target) {
  if (busy.value || loading.value || failed.value || !account.value || subscribed(item.pkg, item.plan)
    || !(item.pkg.soldOut || item.plan.isSoldOut) || item.code !== props.selectedRegion) return
  const current = generation
  busy.value = true
  try {
    const { subscription } = await api.packages.createStockSubscription(item.pkg.id, { planId: item.plan.id, region: item.location })
    if (current !== generation) return
    subscriptions.value = [subscription, ...subscriptions.value.filter(entry => entry.id !== subscription.id)]
    toast.success(t('catalogUX.subscribed'))
    dialog.value?.close()
    expanded.value = true
    await load()
  } catch {
    if (current === generation) {
      toast.error(t('publicSite.market.stockSubscribeFailed'))
      // An interrupted response may still have reached the server.
      await load()
    }
  } finally {
    if (current === generation) busy.value = false
  }
}

async function unsubscribe(id: number) {
  if (busy.value || loading.value || failed.value || !account.value) return
  const current = generation
  busy.value = true
  try {
    await api.packages.deleteStockSubscription(id)
    if (current === generation) subscriptions.value = subscriptions.value.filter(item => item.id !== id)
  } catch {
    if (current === generation) {
      toast.error(t('publicSite.market.stockUnsubscribeFailed'))
      await load()
    }
  } finally {
    if (current === generation) busy.value = false
  }
}

defineExpose({ open, subscribed })
</script>

<template>
  <div v-if="auth.isAuthenticated" class="mb-4 space-y-2 text-sm">
    <div class="flex flex-wrap items-center justify-end gap-3">
      <span v-if="loading" role="status">{{ t('common.loading') }}</span>
      <span v-else-if="failed" role="alert">{{ t('catalogUX.stockError') }}</span>
      <button v-if="failed" class="btn btn-secondary" type="button" @click="load">{{ t('common.retry') }}</button>
      <button class="btn btn-secondary" type="button" :aria-expanded="expanded" aria-controls="market-subscriptions" @click="expanded = !expanded">
        {{ t('publicSite.market.stockSubscriptions', { count: (failed || loading) && !subscriptions.length ? '—' : subscriptions.length }) }}
      </button>
    </div>
    <div v-show="expanded" id="market-subscriptions" class="space-y-2 rounded-md border border-themed bg-themed-surface p-3">
      <p v-if="!failed && !loading && !subscriptions.length" class="text-themed-muted">{{ t('publicSite.market.stockSubscriptionsEmpty') }}</p>
      <div v-for="item in subscriptions" :key="item.id" class="flex flex-wrap items-center justify-between gap-2">
        <span>{{ t('catalogUX.subscription', { pkg: item.packageId, plan: item.planId }) }} · {{ item.region || t('publicSite.market.allRegions') }}</span>
        <button class="btn btn-secondary" type="button" :disabled="busy || loading || failed" @click="unsubscribe(item.id)">{{ t('publicSite.market.stockUnsubscribe') }}</button>
      </div>
    </div>
  </div>
  <dialog ref="dialog" class="stock-dialog rounded-md border border-themed bg-themed-surface p-5 text-themed" aria-labelledby="stock-title" @close="target = null">
    <template v-if="target">
      <h2 id="stock-title" class="text-lg font-semibold">
        {{ target.pkg.soldOut || target.plan.isSoldOut ? t('catalogUX.confirmAlert') : t('catalogUX.restocked') }}
      </h2>
      <p class="mt-4 font-semibold">{{ target.pkg.name }} / {{ target.plan.name }}</p>
      <p class="mt-2 text-sm">{{ target.location ? target.code + ' · ' + target.location : t('publicSite.market.allRegions') }}</p>
      <div v-if="target.pkg.soldOut || target.plan.isSoldOut" class="mt-3 text-sm leading-6 text-themed-muted">
        <p>{{ t('catalogUX.alertHint') }}</p>
        <p v-if="loading" role="status">{{ t('common.loading') }}</p>
        <p v-if="failed" role="alert">{{ t('catalogUX.stockError') }}</p>
      </div>
      <div class="mt-6 flex flex-wrap justify-end gap-2">
        <button type="button" class="btn btn-secondary" @click="dialog?.close()">{{ t('common.cancel') }}</button>
        <button v-if="!target.pkg.soldOut && !target.plan.isSoldOut" type="button" class="btn btn-primary" @click="dialog?.close(); emit('details')">{{ t('catalogUX.viewSpecs') }}</button>
        <button v-else-if="!auth.isAuthenticated" type="button" class="btn btn-primary" @click="login(target)">{{ t('catalogUX.loginAlert') }}</button>
        <button v-else-if="failed" type="button" class="btn btn-primary" @click="load">{{ t('common.retry') }}</button>
        <button v-else type="button" class="btn btn-primary" :disabled="busy || loading || !account || subscribed(target.pkg, target.plan)" @click="confirm(target)">
          {{ subscribed(target.pkg, target.plan) ? t('catalogUX.subscribed') : t('publicSite.market.stockSubscribe') }}
        </button>
      </div>
    </template>
  </dialog>
</template>

<style scoped>
.stock-dialog {
  margin: auto;
  width: min(28rem, calc(100vw - 2rem));
  max-height: calc(100dvh - 2rem);
  overflow-y: auto;
  overscroll-behavior: contain;
  box-shadow: var(--surface-shadow);
  overflow-wrap: anywhere;
}
.stock-dialog::backdrop { background: rgb(0 0 0 / .5); }
</style>
