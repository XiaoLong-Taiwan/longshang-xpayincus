<script setup lang="ts">
import { ref, onMounted, onUnmounted, computed, watch, nextTick } from 'vue'
import { useRouter, useRoute } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { useAuthStore } from '@/stores/auth'
import { useInboxStore } from '@/stores/inbox'
import { LogOut, Menu, PanelLeft, Search, Server, SquareTerminal, UserRound } from 'lucide-vue-next'
import ThemeSelector from '@/components/ThemeSelector.vue'
import LanguageSelector from '@/components/LanguageSelector.vue'
import { dashboardPath } from '@/utils/app-paths'
import { useBrand } from '@/composables/useBrand'
import { useWorkspacePosition } from '@/composables/useWorkspacePosition'
import SideNav from './SideNav.vue'
import UserAvatar from '@/components/UserAvatar.vue'
import NotificationBell from '@/components/NotificationBell.vue'
import { instancesPath, loginPath, profilePath, terminalPath } from '@/utils/app-paths'

const isAdminEntry = import.meta.env.VITE_APP_ENTRY === 'admin'

const router = useRouter()
const route = useRoute()
const { t } = useI18n()
const searchShortcut = /Mac|iPad|iPhone/.test(navigator.platform) ? '⌘ K' : 'Ctrl K'

// 分栏布局页面：左栏独立滚动，右栏固定
const isSplitPane = computed(() => route.name === 'instance-create')
// 終端頁需要把高度交給終端面板本身，避免桌面工作區因頁面內距產生外層捲軸。
const isTerminalPane = computed(() => route.name === 'terminal')
const authStore = useAuthStore()
const inboxStore = useInboxStore()
const brand = useBrand()
const languageSelector = ref<InstanceType<typeof LanguageSelector>>()
const themeSelector = ref<InstanceType<typeof ThemeSelector>>()
useWorkspacePosition(() => authStore.user?.id)
const nav = ref<InstanceType<typeof SideNav>>()
const bell = ref<InstanceType<typeof NotificationBell>>()
const tablet = window.matchMedia('(min-width: 768px) and (max-width: 1199px)')
const desktop = window.matchMedia('(min-width: 768px)')
const sidebarCollapsed = ref(tablet.matches)
const wideCollapsed = ref(false)
function toggleSidebar() {
  sidebarCollapsed.value = !sidebarCollapsed.value
  if (!tablet.matches) wideCollapsed.value = sidebarCollapsed.value
}
const mobileMenuOpen = ref<boolean>(false)
const drawerButton = ref<HTMLButtonElement>()
const userMenuOpen = ref<boolean>(false)
const userMenuRef = ref<HTMLElement | null>(null)
const accountProfilePath = profilePath()
const accountTerminalPath = terminalPath()
const accountInstancesPath = instancesPath()
const accountLoginPath = loginPath()
const routeThemeClass = computed(() => {
  const rawName = typeof route.name === 'string'
    ? route.name
    : route.path.split('/').filter(Boolean)[0] || 'home'
  return `kawaii-route-${rawName.replace(/[^a-z0-9-]/gi, '-').toLowerCase()}`
})

async function handleLogout(): Promise<void> {
  userMenuOpen.value = false
  inboxStore.stopPolling()
  await authStore.logout()
  router.push(accountLoginPath)
}

function closeMenus(restore = false) {
  const trigger = userMenuOpen.value ? userMenuRef.value : null
  userMenuOpen.value = false
  languageSelector.value?.closePanel(restore)
  themeSelector.value?.closePanel(restore)
  bell.value?.closePanel(restore)
  if (restore) trigger?.querySelector('button')?.focus()
}
function adjustLayout() {
  closeMenus()
  closeMobileMenu()
  sidebarCollapsed.value = tablet.matches || wideCollapsed.value
}
function findPage() {
  closeMenus()
  closeMobileMenu()
  void nextTick(() => nav.value?.openSearch())
}
function onShortcut(event: KeyboardEvent) {
  if (event.defaultPrevented || event.isComposing) return
  if (event.key === 'Escape') {
    closeMenus(true)
    return
  }
  if (!(event.metaKey || event.ctrlKey) || event.key.toLowerCase() !== 'k' ||
      event.altKey || event.shiftKey || route.name === 'terminal' ||
      (event.target instanceof Element && event.target.closest('input, textarea, select, [contenteditable], .xterm, [role="dialog"]')) ||
      document.querySelector('[aria-modal="true"]')) return
  event.preventDefault()
  findPage()
}
watch(() => route.fullPath, () => { closeMenus(); closeMobileMenu() })
let position = history.state?.position
const removeTracker = router.afterEach((_to, _from, failure) => {
  if (!failure) position = history.state?.position
})
const removeGuard = router.beforeEach(() => {
  if (position === history.state?.position) return
  if (mobileMenuOpen.value || nav.value?.dismissSearch()) {
    closeMobileMenu()
    return false
  }
})

function toggleMobileMenu() {
  closeMenus()
  mobileMenuOpen.value = !mobileMenuOpen.value
}

function closeMobileMenu() {
  if (!mobileMenuOpen.value) return
  mobileMenuOpen.value = false
  if (!desktop.matches) void nextTick(() => drawerButton.value?.focus())
}

function toggleUserMenu() {
  const open = !userMenuOpen.value
  closeMenus()
  userMenuOpen.value = open
}

function onAccountFocusOut(event: FocusEvent) {
  if (event.relatedTarget instanceof Node && !userMenuRef.value?.contains(event.relatedTarget)) {
    userMenuOpen.value = false
  }
}

function navigateTo(path: string) {
  router.push(path)
  userMenuOpen.value = false
}

function handleClickOutside(event: MouseEvent) {
  if (userMenuRef.value && !userMenuRef.value.contains(event.target as Node)) {
    userMenuOpen.value = false
  }
}

onMounted(() => {
  document.addEventListener('click', handleClickOutside)
  document.addEventListener('keydown', onShortcut)
  desktop.addEventListener('change', adjustLayout)
  tablet.addEventListener('change', adjustLayout)
  // 启动站内信轮询
  inboxStore.startPolling()
})

onUnmounted(() => {
  document.removeEventListener('click', handleClickOutside)
  document.removeEventListener('keydown', onShortcut)
  desktop.removeEventListener('change', adjustLayout)
  tablet.removeEventListener('change', adjustLayout)
  removeGuard()
  removeTracker()
  inboxStore.stopPolling()
})
</script>

<template>
  <div class="kawaii-app-shell flex min-h-0 flex-col overflow-hidden" :class="routeThemeClass">
    <header class="kawaii-topbar flex shrink-0 items-center gap-1 px-2 min-[336px]:gap-2 min-[336px]:px-3 sm:gap-3 sm:px-5" :inert="mobileMenuOpen">
      <button
        ref="drawerButton"
        type="button"
        class="kawaii-header-icon md:!hidden"
        :aria-label="t('nav.openMenu')"
        :aria-expanded="mobileMenuOpen"
        aria-controls="console-side-nav"
        @click="toggleMobileMenu"
      >
        <Menu :size="18" aria-hidden="true" />
      </button>
      <button
        type="button"
        class="kawaii-header-icon !hidden md:!inline-flex"
        :aria-label="sidebarCollapsed ? t('consoleUX.expand') : t('nav.collapseSidebar')"
        aria-controls="console-side-nav"
        :aria-expanded="!sidebarCollapsed"
        @click="toggleSidebar"
      >
        <PanelLeft :size="16" aria-hidden="true" />
      </button>

      <RouterLink
        :to="dashboardPath()"
        :title="brand.brandName"
        :aria-label="brand.brandName"
        class="console-brand hidden min-w-0 items-center gap-2 rounded-md px-1.5 py-1 font-medium min-[368px]:inline-flex"
      >
        <img :src="brand.brandLogoUrl" alt="" class="h-7 w-7 shrink-0 rounded-md object-cover" />
        <span class="hidden truncate md:block">{{ brand.brandName }}</span>
      </RouterLink>

      <div class="ms-auto flex shrink-0 items-center gap-1 sm:gap-2">
        <button
          type="button" class="kawaii-header-icon search-trigger"
          :title="t('consoleUX.search') + ' (' + searchShortcut + ')'"
          :aria-label="t('consoleUX.search')" aria-keyshortcuts="Control+k Meta+k"
          @click="findPage"
        >
          <Search :size="16" aria-hidden="true" />
          <span class="hidden truncate md:inline">{{ t('consoleUX.search') }}</span>
          <kbd aria-hidden="true" class="ms-auto hidden shrink-0 rounded border px-1.5 font-mono text-xs md:block">{{ searchShortcut }}</kbd>
        </button>
        <button
          v-if="!isAdminEntry"
          type="button"
          class="kawaii-header-icon !hidden sm:!inline-flex"
          :title="t('nav.terminal')"
          :aria-label="t('nav.terminal')"
          @click="router.push(accountTerminalPath)"
        >
          <SquareTerminal :size="18" aria-hidden="true" />
        </button>
        <NotificationBell ref="bell" @opening="closeMenus()" />
        <LanguageSelector ref="languageSelector" @opening="closeMenus()" />
        <ThemeSelector ref="themeSelector" @opening="closeMenus()" />
        <div ref="userMenuRef" class="relative" @focusout="onAccountFocusOut">
          <button
            type="button"
            class="kawaii-header-icon account-trigger"
            :title="authStore.user?.username"
            :aria-label="t('consoleUX.account') + ' · ' + (authStore.user?.username || '')"
            :aria-expanded="userMenuOpen" aria-controls="account-options"
            @click.stop="toggleUserMenu"
          >
            <UserAvatar
              :username="authStore.user?.username || ''"
              :email="authStore.user?.email"
              :avatar-style="authStore.user?.avatarStyle || 'bigSmile'"
              :size="24"
            />
          </button>
          <Transition
            enter-active-class="transition ease-out duration-100"
            enter-from-class="opacity-0 scale-95"
            leave-active-class="transition ease-in duration-75"
            leave-to-class="opacity-0 scale-95"
          >
            <div
              v-if="userMenuOpen" id="account-options"
              class="kawaii-menu-panel absolute right-0 z-50 mt-2 w-56 rounded-lg border p-1"
            >
              <div class="mb-1 truncate border-b border-themed px-2 py-2 text-sm font-medium" :title="authStore.user?.username">
                {{ authStore.user?.username }}
              </div>
              <button type="button" class="kawaii-menu-item" @click="navigateTo(accountProfilePath)">
                <UserRound :size="16" aria-hidden="true" />{{ t('userMenu.profile') }}
              </button>
              <button v-if="!isAdminEntry" type="button" class="kawaii-menu-item" @click="navigateTo(accountInstancesPath)">
                <Server :size="16" aria-hidden="true" />{{ t('userMenu.myInstances') }}
              </button>
              <div class="my-1 border-t border-themed"></div>
              <button type="button" class="kawaii-menu-item account-logout" @click="handleLogout">
                <LogOut :size="16" aria-hidden="true" />{{ t('userMenu.logout') }}
              </button>
            </div>
          </Transition>
        </div>
      </div>
    </header>

    <div class="flex min-h-0 min-w-0 flex-1">
      <SideNav
        ref="nav"
        :collapsed="sidebarCollapsed"
        :mobile-open="mobileMenuOpen"
        @close-mobile="closeMobileMenu"
      />
      <main
        ref="workspace" :inert="mobileMenuOpen"
        class="kawaii-workspace min-h-0 min-w-0 flex-1 px-4 py-4 sm:px-6 sm:py-5 lg:px-8"
        :class="isSplitPane || mobileMenuOpen ? 'overflow-hidden' : isTerminalPane ? 'overflow-auto md:overflow-hidden' : 'overflow-auto'"
      >
        <div class="mx-auto w-full" :class="isSplitPane || isTerminalPane ? 'h-full' : 'max-w-[1680px]'">
          <slot />
        </div>
      </main>
    </div>
  </div>
</template>

<style scoped>
.kawaii-app-shell {
  height: 100vh;
  height: 100dvh;
  padding: env(safe-area-inset-top, 0px) env(safe-area-inset-right, 0px) 0 env(safe-area-inset-left, 0px);
}

.kawaii-topbar {
  position: relative;
  z-index: 30;
  height: var(--app-header-height);
  border-bottom: 1px solid color-mix(in srgb, var(--border) 70%, transparent);
  background-color: color-mix(in srgb, var(--card) 92%, transparent);
  backdrop-filter: blur(12px);
}

.kawaii-topbar :deep(.kawaii-header-icon) {
  display: inline-flex;
  flex-shrink: 0;
  align-items: center;
  justify-content: center;
  min-width: 2.25rem;
  height: 2.25rem;
  padding: 0;
  border-radius: var(--radius);
  color: var(--foreground) !important;
}

.console-brand:hover,
.kawaii-topbar :deep(.kawaii-header-icon:is(:hover, [aria-expanded="true"])) {
  background-color: var(--accent) !important;
}

.kawaii-topbar .search-trigger {
  border: 1px solid var(--border);
  color: var(--muted-foreground) !important;
  background-color: color-mix(in srgb, var(--muted) 25%, transparent);
  font-size: 0.875rem;
}

.search-trigger kbd {
  background-color: var(--muted);
  border-color: var(--border);
  line-height: 1.125rem;
}

.kawaii-topbar .account-trigger {
  min-width: 1.5rem;
  height: 1.5rem;
}

#account-options {
  max-width: calc(100vw - 2rem);
  max-height: calc(100dvh - var(--app-header-height) - 1rem - env(safe-area-inset-top, 0px) - env(safe-area-inset-bottom, 0px));
  overflow-y: auto;
}

#account-options .kawaii-menu-item {
  display: flex;
  align-items: center;
  gap: 0.5rem;
  width: 100%;
  min-height: 2rem;
  border-radius: var(--radius);
  padding: 0.375rem 0.5rem;
  font-size: 0.875rem;
  text-align: start;
}

#account-options .account-logout {
  color: var(--destructive) !important;
}

@media (min-width: 768px) {
  .kawaii-topbar .search-trigger {
    width: clamp(12rem, 20vw, 16rem);
    justify-content: flex-start;
    gap: 0.375rem;
    padding-inline: 0.375rem;
  }
}
@media (pointer: coarse), (max-width: 767px) {
  .kawaii-topbar :deep(.kawaii-header-icon),
  .kawaii-topbar :deep(.theme-selector > button),
  .kawaii-topbar :deep(.language-selector > button),
  #account-options .kawaii-menu-item {
    min-height: 2.75rem;
    min-width: 2.75rem;
  }
}
@media (max-width: 767px) {
  .kawaii-workspace {
    padding-bottom: calc(1rem + env(safe-area-inset-bottom, 0px));
  }
}
@media (max-width: 639px) {
  .kawaii-topbar :deep(#notification-panel) {
    top: var(--app-header-height);
  }
}
</style>
