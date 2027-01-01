<script setup lang="ts">
import { computed } from 'vue'
import { useRouter } from 'vue-router'
import { useAuthStore } from '@/stores/auth'
import { dashboardPath, helpPath, isAdminEntry, loginPath } from '@/utils/app-paths'
import { CUSTOMER_BASE_URL } from '@/utils/runtime-config'

const router = useRouter()
const auth = useAuthStore()
const signedIn = computed(() => auth.isAuthenticated && auth.isAdmin === isAdminEntry)
const destination = computed(() => signedIn.value ? dashboardPath() : isAdminEntry ? loginPath() : '/')
const previous = computed(() => {
  const back = router.options.history.state.back
  if (typeof back !== 'string' || !/^\/(?![/\\])/.test(back)) return undefined
  const resolved = router.resolve(back)
  if (!resolved.name || resolved.name === 'not-found' || resolved.path === destination.value ||
    resolved.matched.some(record => record.redirect) || (resolved.meta.requiresAuth && !signedIn.value) ||
    (resolved.meta.requiresAdmin && !auth.isAdmin) || (resolved.meta.requiresUser && auth.isAdmin)) return undefined
  if (resolved.meta.requiresAuth || ['portal', 'market', 'help', 'help-article'].includes(String(resolved.name))) return resolved.path
  return undefined
})

const publicHelp = computed(() => {
  if (!isAdminEntry || !CUSTOMER_BASE_URL) return undefined
  try {
    const url = new URL('/help', CUSTOMER_BASE_URL)
    if (['http:', 'https:'].includes(url.protocol) && !url.username && !url.password && url.origin !== location.origin) return url.href
  } catch { /* Unconfigured external portal. */ }
  return undefined
})
</script>

<template>
  <div class="flex min-h-svh items-center justify-center p-5 text-center">
    <div class="max-w-md space-y-3">
      <h1 class="text-7xl font-semibold leading-none tracking-tight text-primary sm:text-8xl">404</h1>
      <p class="text-xl font-semibold tracking-tight">{{ $t('error.notFound') }}</p>
      <div class="flex flex-wrap justify-center gap-3 pt-3">
        <RouterLink v-if="previous" replace class="btn-secondary" :to="previous">{{ $t('serviceUX.previous') }}</RouterLink>
        <RouterLink replace :to="destination" class="btn-primary">
          {{ signedIn ? $t('serviceUX.workspace') : isAdminEntry ? $t('auth.login') : $t('error.backHome') }}
        </RouterLink>
      </div>
      <div class="text-sm text-themed-muted underline-offset-4">
        <RouterLink v-if="!isAdminEntry" replace class="underline hover:text-themed" :to="helpPath()">{{ $t('serviceUX.publicHelp') }}</RouterLink>
        <a v-else-if="publicHelp" class="underline hover:text-themed" :href="publicHelp" rel="noreferrer">{{ $t('serviceUX.publicHelp') }}</a>
      </div>
    </div>
  </div>
</template>
