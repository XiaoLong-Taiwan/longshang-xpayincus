<script setup lang="ts">
import { computed, onMounted, ref, watch } from 'vue'
import { RouterLink, useRoute, useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { useAuthStore } from '@/stores/auth'
import { useConfigStore } from '@/stores/config'
import { useEventListener, useMediaQuery } from '@vueuse/core'
import { Menu, X } from 'lucide-vue-next'
import ThemeSelector from '@/components/ThemeSelector.vue'
import LanguageSelector from '@/components/LanguageSelector.vue'
import { useBrand } from '@/composables/useBrand'
import { dashboardPath, helpPath, loginPath, marketPath, registerPath } from '@/utils/app-paths'

const route = useRoute()
const router = useRouter()
const { t } = useI18n()
const authStore = useAuthStore()
const configStore = useConfigStore()
const brand = useBrand()

const drawer = ref<HTMLDialogElement>()
const mobileOpen = ref(false)
const desktop = useMediaQuery('(min-width: 1024px)')
const logo = ref<HTMLImageElement>()

const navigation = computed(() => [
  { label: t('publicSite.nav.home'), compactLabel: t('publicSite.nav.overview'), to: '/' },
  { label: t('publicSite.nav.products'), compactLabel: t('publicSite.nav.products'), to: marketPath() },
  { label: t('publicSite.nav.help'), compactLabel: t('publicSite.nav.help'), to: helpPath() }
])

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

const primaryActionCompactLabel = computed(() => {
  if (authStore.isAuthenticated) {
    return t('publicSite.actions.consoleCompact')
  }

  if (isLoginRoute.value && configStore.registrationEnabled) {
    return t('auth.register')
  }

  if (isRegisterRoute.value || isForgotPasswordRoute.value) {
    return t('auth.login')
  }

  return t('publicSite.actions.signIn')
})

const scrolled = ref(false)

function onScroll() {
  scrolled.value = window.scrollY > 20
}

function openNavigation() {
  drawer.value?.showModal()
  mobileOpen.value = true
}

watch(desktop, isDesktop => {
  if (isDesktop && drawer.value?.open) {
    drawer.value.close()
    logo.value?.closest('a')?.focus({ preventScroll: true })
  }
})
watch(() => route.path, () => drawer.value?.close())

function isActive(path: string): boolean {
  if (path === '/') {
    return route.path === '/'
  }

  return route.path.startsWith(path)
}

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

useEventListener('scroll', onScroll, { passive: true })
onMounted(() => {
  void configStore.loadPublicConfig()
  onScroll()
})
</script>

<template>
  <header class="public-frame pointer-events-none fixed inset-x-0 top-0 z-50 lg:pt-3">
    <div class="site-bar pointer-events-auto flex min-h-16 items-center gap-2 px-3 sm:px-4" :class="scrolled ? 'scrolled' : undefined">
      <RouterLink to="/" class="mr-auto flex min-w-0 items-center gap-2.5" :aria-label="brand.brandName" :title="brand.brandName">
        <img ref="logo" :src="brand.brandLogoUrl" alt="" class="h-7 w-7 shrink-0 rounded-md object-contain" />
        <span class="truncate text-sm font-semibold tracking-tight lg:text-lg">{{ brand.brandName }}</span>
      </RouterLink>

      <nav v-if="desktop" class="flex shrink-0 items-center gap-1" :aria-label="t('publicSite.footer.explore')">
        <RouterLink
          v-for="item in navigation" :key="item.to" :to="item.to" class="nav-link"
          :aria-current="isActive(item.to) ? 'page' : undefined"
        >
          {{ item.label }}
        </RouterLink>
      </nav>
      <div class="flex shrink-0 items-center gap-1">
        <LanguageSelector v-if="desktop" />
        <ThemeSelector />
      </div>
      <span v-if="desktop" class="h-4 w-px bg-[var(--border)]" aria-hidden="true"></span>
      <button
        v-if="desktop || authStore.isAuthenticated"
        type="button" class="account-button" @click="handlePrimaryAction"
      >
        {{ desktop ? primaryActionLabel : primaryActionCompactLabel }}
      </button>
      <button
        v-if="!desktop"
        type="button" class="menu-button" aria-controls="public-navigation" aria-haspopup="dialog"
        :aria-expanded="mobileOpen" :aria-label="t('nav.openMenu')" @click="openNavigation"
      >
        <Menu :size="20" aria-hidden="true" />
      </button>
    </div>
  </header>

  <dialog
    id="public-navigation" ref="drawer" class="public-drawer" aria-labelledby="public-navigation-title"
    @click.self="drawer?.close()" @close="mobileOpen = false"
  >
    <div class="flex min-h-full flex-col">
      <div class="flex items-center justify-between gap-3 border-b border-themed p-4">
        <h2 id="public-navigation-title" class="min-w-0 font-semibold">{{ brand.brandName }}</h2>
        <button type="button" class="menu-button" autofocus :aria-label="t('common.close')" @click="drawer?.close()">
          <X :size="20" aria-hidden="true" />
        </button>
      </div>
      <nav class="flex flex-1 flex-col gap-2 p-4" :aria-label="t('publicSite.footer.explore')">
        <RouterLink
          v-for="item in navigation" :key="item.to" :to="item.to" class="nav-link"
          :aria-current="isActive(item.to) ? 'page' : undefined" @click="drawer?.close()"
        >
          {{ item.compactLabel }}
        </RouterLink>
      </nav>
      <div class="drawer-actions border-t border-themed p-4">
        <div v-if="mobileOpen" class="mb-3 flex gap-2">
          <LanguageSelector align="start" />
          <ThemeSelector align="start" />
        </div>
        <button type="button" class="account-button w-full" @click="drawer?.close(); handlePrimaryAction()">
          {{ primaryActionLabel }}
        </button>
      </div>
    </div>
  </dialog>
</template>

<style scoped>
.site-bar {
  border-bottom: 1px solid color-mix(in srgb, var(--foreground) 10%, transparent);
  background-color: var(--card);
  box-shadow: var(--surface-shadow);
  transition: background-color .2s, box-shadow .2s;
}
.site-bar.scrolled { box-shadow: 0 4px 8px rgb(0 0 0 / .1); }
@supports ((backdrop-filter: blur(1px)) or (-webkit-backdrop-filter: blur(1px))) {
  .site-bar {
    background-color: color-mix(in srgb, var(--card) 45%, transparent);
    -webkit-backdrop-filter: blur(12px) saturate(125%);
    backdrop-filter: blur(12px) saturate(125%);
  }
  .site-bar.scrolled { background-color: color-mix(in srgb, var(--card) 80%, transparent); }
}
@media (prefers-reduced-transparency: reduce) {
  .site-bar, .site-bar.scrolled { background-color: var(--card); }
}
.nav-link, .account-button, .menu-button {
  display: inline-flex;
  align-items: center;
  flex-shrink: 0;
  min-height: 2.5rem;
  border-radius: var(--radius);
  font-weight: 500;
  transition: background-color .15s, color .15s;
}
.nav-link { color: var(--muted-foreground); padding: .375rem .75rem; }
.nav-link[aria-current=page], .nav-link:hover, .menu-button:hover { color: var(--foreground); background: var(--accent); }
.account-button {
  justify-content: center;
  background: var(--primary);
  color: var(--primary-foreground);
  padding: .375rem 1rem;
}
.account-button:hover { background: color-mix(in srgb, var(--primary) 85%, var(--card)); }
.menu-button { min-height: 2.75rem; width: 2.75rem; justify-content: center; }
.public-drawer {
  margin: 0 0 0 auto;
  width: min(24rem, 100vw);
  max-width: 100%;
  height: 100dvh;
  max-height: 100%;
  padding: 0;
  border: 0;
  border-radius: var(--radius) 0 0 var(--radius);
  background: var(--background);
  color: var(--foreground);
  overflow-wrap: anywhere;
  overscroll-behavior: contain;
}
.public-drawer::backdrop { background: rgb(0 0 0 / .45); }
:global(html:has(.public-drawer[open])) { overflow: hidden; }
.public-drawer .nav-link { min-height: 3rem; padding-inline: 1rem; }
.drawer-actions { padding-bottom: max(1rem, env(safe-area-inset-bottom)); }
@media (min-width: 1024px) {
  .site-bar { border-width: 1px; border-radius: var(--radius); }
}
@media (max-width: 1023px) {
  .nav-link, .account-button { font-size: .875rem; }
  .account-button { min-height: 2.75rem; padding-inline: .75rem; }
  :deep(.preference-trigger) { width: 2.75rem; height: 2.75rem; }
}
</style>
