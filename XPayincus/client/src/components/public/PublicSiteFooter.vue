<script setup lang="ts">
import { computed } from 'vue'
import { RouterLink, useRoute, useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { useAuthStore } from '@/stores/auth'
import { useConfigStore } from '@/stores/config'
import { useBrand } from '@/composables/useBrand'
import { dashboardPath, forgotPasswordPath, helpPath, loginPath, marketPath, registerPath } from '@/utils/app-paths'

const route = useRoute()
const router = useRouter()
const { t } = useI18n()
const authStore = useAuthStore()
const configStore = useConfigStore()
const brand = useBrand()

const isLoginRoute = computed(() => route.name === 'login')
const isRegisterRoute = computed(() => route.name === 'register')
const isForgotPasswordRoute = computed(() => route.name === 'forgot-password')
const consoleTarget = computed(() => dashboardPath())

const primaryActionLabel = computed(() => {
  if (authStore.isAuthenticated) {
    return t('publicSite.actions.console')
  }

  if (isLoginRoute.value && configStore.registrationEnabled) {
    return t('auth.register')
  }

  if (isRegisterRoute.value || isForgotPasswordRoute.value) {
    return t('auth.login')
  }

  return t('publicSite.actions.signIn')
})

const secondaryAction = computed(() => (
  route.name === 'market'
    ? { to: '/', label: t('publicSite.nav.overview') }
    : { to: marketPath(), label: t('publicSite.actions.browseProducts') }
))

const accountLinks = computed(() => {
  if (authStore.isAuthenticated) {
    return [{ label: t('publicSite.actions.consoleCompact'), to: consoleTarget.value }]
  }

  return [
    { label: t('auth.login'), to: loginPath() },
    ...(configStore.registrationEnabled ? [{ label: t('auth.register'), to: registerPath() }] : []),
    { label: t('auth.forgotPasswordLink'), to: forgotPasswordPath() }
  ]
})

function handlePrimaryAction(): void {
  if (authStore.isAuthenticated) {
    void router.push(consoleTarget.value)
    return
  }

  if (isLoginRoute.value && configStore.registrationEnabled) {
    void router.push(registerPath())
    return
  }

  if (isRegisterRoute.value || isForgotPasswordRoute.value) {
    void router.push(loginPath())
    return
  }

  void router.push(loginPath())
}

void configStore.loadPublicConfig()
</script>

<template>
  <footer class="site-footer border-t border-themed">
    <div class="public-frame public-content py-6 md:py-9">
      <div class="flex flex-col items-center justify-between gap-5 md:flex-row md:gap-8">
        <div class="min-w-0 text-center md:max-w-[45%] md:text-left">
          <RouterLink to="/" class="inline-flex max-w-full items-center gap-2.5 font-semibold tracking-tight">
            <img :src="brand.brandLogoUrl" alt="" class="h-8 w-8 shrink-0 rounded-md object-contain" />
            <span>{{ brand.brandName }}</span>
          </RouterLink>
          <p class="mt-1 text-balance text-sm leading-relaxed text-themed-muted">{{ brand.brandSubtitle }}</p>
        </div>
        <nav class="footer-links" :aria-label="t('publicSite.footer.explore')">
          <RouterLink to="/">{{ t('publicSite.nav.home') }}</RouterLink>
          <RouterLink :to="marketPath()">{{ t('publicSite.nav.products') }}</RouterLink>
          <RouterLink :to="helpPath()">{{ t('publicSite.nav.help') }}</RouterLink>
        </nav>
      </div>

      <div class="mt-5 flex flex-col items-center justify-between gap-4 border-t border-themed pt-4 lg:flex-row">
        <p class="max-w-xl text-center text-sm leading-relaxed text-themed-muted lg:text-left">{{ t('publicSite.footer.description') }}</p>
        <div class="flex flex-wrap justify-center gap-2">
          <RouterLink class="btn btn-secondary" :to="secondaryAction.to">{{ secondaryAction.label }}</RouterLink>
          <button type="button" class="btn btn-primary" @click="handlePrimaryAction">{{ primaryActionLabel }}</button>
        </div>
      </div>
      <div class="mt-3 flex flex-col-reverse items-center justify-between gap-x-6 lg:flex-row">
        <p class="text-center text-xs leading-5 text-themed-muted lg:text-left">{{ t('publicSite.footer.purchaseHint') }}</p>
        <nav class="footer-links" :aria-label="t('publicSite.footer.account')">
          <RouterLink v-for="link in accountLinks" :key="link.to" :to="link.to">{{ link.label }}</RouterLink>
        </nav>
      </div>
    </div>
  </footer>
</template>

<style scoped>
.site-footer { overflow-wrap: anywhere; }
.footer-links {
  display: flex;
  flex-wrap: wrap;
  justify-content: center;
  gap: .25rem;
  font-size: .875rem;
  font-weight: 500;
  color: var(--muted-foreground);
}
.footer-links a {
  display: inline-flex;
  align-items: center;
  min-height: 2.75rem;
  padding: .5rem .75rem;
  border-radius: var(--radius);
  text-align: center;
}
.footer-links a:hover, .footer-links a:focus-visible {
  background: color-mix(in srgb, var(--primary) 5%, transparent);
  color: var(--primary);
}
</style>
