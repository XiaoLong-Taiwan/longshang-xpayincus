<script setup lang="ts">
import { ref, onMounted, onUnmounted, computed, watch, nextTick } from 'vue'
import { useRouter, useRoute } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { useAuthStore } from '@/stores/auth'
import { useThemeStore } from '@/stores/theme'
import { useInboxStore } from '@/stores/inbox'
import { supportedLocales, setLocale, type Locale } from '@/locales'
import { useBrand } from '@/composables/useBrand'
import { useWorkspacePosition } from '@/composables/useWorkspacePosition'
import SideNav from './SideNav.vue'
import UserAvatar from '@/components/UserAvatar.vue'
import NotificationBell from '@/components/NotificationBell.vue'
import { instancesPath, loginPath, profilePath, terminalPath } from '@/utils/app-paths'

const isAdminEntry = import.meta.env.VITE_APP_ENTRY === 'admin'

const router = useRouter()
const route = useRoute()
const { locale } = useI18n()

// 分栏布局页面：左栏独立滚动，右栏固定
const isSplitPane = computed(() => route.name === 'instance-create')
const authStore = useAuthStore()
const themeStore = useThemeStore()
const inboxStore = useInboxStore()
const brand = useBrand()
const langMenuOpen = ref(false)
const langMenuRef = ref<HTMLElement | null>(null)
const workspace = useWorkspacePosition(() => authStore.user?.id)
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

const { t } = useI18n()

function getThemeTooltip(): string {
  switch (themeStore.mode) {
    case 'dark': return t('theme.dark')
    case 'light': return t('theme.light')
    default: return t('theme.system')
  }
}

function closeMenus(restore = false) {
  const trigger = userMenuOpen.value ? userMenuRef.value : langMenuOpen.value ? langMenuRef.value : null
  userMenuOpen.value = false
  langMenuOpen.value = false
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

function navigateTo(path: string) {
  router.push(path)
  userMenuOpen.value = false
}

function handleClickOutside(event: MouseEvent) {
  if (userMenuRef.value && !userMenuRef.value.contains(event.target as Node)) {
    userMenuOpen.value = false
  }
  if (langMenuRef.value && !langMenuRef.value.contains(event.target as Node)) {
    langMenuOpen.value = false
  }
}

function toggleLangMenu() {
  const open = !langMenuOpen.value
  closeMenus()
  langMenuOpen.value = open
}

function changeLocale(code: Locale) {
  setLocale(code)
  closeMenus(true)
}

function getCurrentLocaleShort(): string {
  switch (locale.value) {
    case 'zh-CN':
      return '简'
    case 'zh-TW':
      return '繁'
    case 'en':
    default:
      return 'EN'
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
  <div class="kawaii-app-shell flex min-h-0 overflow-hidden" :class="routeThemeClass">
    <!-- 侧边导航 -->
    <SideNav
      ref="nav"
      :collapsed="sidebarCollapsed" 
      :mobile-open="mobileMenuOpen"
      @close-mobile="closeMobileMenu"
    />

    <!-- 主内容区 -->
    <div class="flex min-h-0 min-w-0 flex-1 flex-col" :inert="mobileMenuOpen">
      <!-- 顶部栏 -->
      <header class="kawaii-topbar nimbus-topbar flex h-14 shrink-0 items-center justify-between gap-2 px-3 sm:px-4 md:px-6 border-b border-themed">
        <div class="flex min-w-0 items-center gap-2 md:gap-4">
          <!-- Mobile: Hamburger menu -->
          <button 
            ref="drawerButton"
            class="kawaii-header-icon md:!hidden p-1.5 rounded transition-colors touch-target"
            :aria-label="t('nav.openMenu')"
            :aria-expanded="mobileMenuOpen"
            aria-controls="console-side-nav"
            @click="toggleMobileMenu"
          >
            <svg class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M4 6h16M4 12h16M4 18h16" />
            </svg>
          </button>

          <!-- Desktop: Toggle sidebar -->
          <button 
            class="kawaii-header-icon !hidden md:!block p-1.5 rounded transition-colors"
            :aria-label="sidebarCollapsed ? t('consoleUX.expand') : t('nav.collapseSidebar')"
            aria-controls="console-side-nav"
            :aria-expanded="!sidebarCollapsed"
            @click="toggleSidebar"
          >
            <svg class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M4 6h16M4 12h16M4 18h16" />
            </svg>
          </button>

          <button type="button" class="kawaii-header-icon search-trigger gap-2" :title="t('consoleUX.search') + ' (Ctrl / ⌘ K)'"
            :aria-label="t('consoleUX.search')" aria-keyshortcuts="Control+k Meta+k" @click="findPage">
            <svg class="w-4 h-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true">
              <circle cx="10" cy="10" r="7"/><path d="m16 16 5 5"/>
            </svg>
            <span class="hidden lg:inline text-sm">{{ t('consoleUX.search') }}</span>
          </button>
          <!-- Mobile: Logo -->
          <div class="flex min-w-0 items-center gap-2 md:hidden">
            <img
              :src="brand.brandLogoUrl"
              :alt="brand.brandName"
              class="w-6 h-6 rounded flex-shrink-0"
            />
            <span class="truncate text-sm font-semibold text-themed">{{ brand.brandName }}</span>
          </div>

        </div>

        <!-- 右侧菜单 -->
        <div class="flex shrink-0 items-center gap-1 sm:gap-2 md:gap-3">
          <!-- 终端管理入口 -->
          <button
            v-if="!isAdminEntry"
            class="kawaii-header-icon header-terminal p-1.5 rounded transition-colors touch-target"
            :title="t('nav.terminal')"
            :aria-label="t('nav.terminal')"
            @click="router.push(accountTerminalPath)"
          >
            <svg class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M8 9l3 3-3 3m5 0h3M5 20h14a2 2 0 002-2V6a2 2 0 00-2-2H5a2 2 0 00-2 2v12a2 2 0 002 2z" />
            </svg>
          </button>

          <!-- 站内信铃铛 -->
          <NotificationBell ref="bell" @opening="closeMenus()" />

          <!-- 主题切换按钮 -->
          <button
            class="kawaii-header-icon theme-toggle relative group p-1.5 rounded transition-colors touch-target"
            :title="getThemeTooltip()"
            :aria-label="t('nav.toggleTheme')"
            @click="themeStore.toggleTheme"
          >
            <!-- 深色图标 (月亮) -->
            <svg 
              v-if="themeStore.mode === 'dark'" 
              class="w-5 h-5" 
              fill="none" 
              stroke="currentColor" 
              viewBox="0 0 24 24"
            >
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M20.354 15.354A9 9 0 018.646 3.646 9.003 9.003 0 0012 21a9.003 9.003 0 008.354-5.646z" />
            </svg>
            <!-- 浅色图标 (太阳) -->
            <svg 
              v-else-if="themeStore.mode === 'light'" 
              class="w-5 h-5" 
              fill="none" 
              stroke="currentColor" 
              viewBox="0 0 24 24"
            >
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M12 3v1m0 16v1m9-9h-1M4 12H3m15.364 6.364l-.707-.707M6.343 6.343l-.707-.707m12.728 0l-.707.707M6.343 17.657l-.707.707M16 12a4 4 0 11-8 0 4 4 0 018 0z" />
            </svg>
            <!-- 系统图标 (显示器) -->
            <svg 
              v-else 
              class="w-5 h-5" 
              fill="none" 
              stroke="currentColor" 
              viewBox="0 0 24 24"
            >
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M9.75 17L9 20l-1 1h8l-1-1-.75-3M3 13h18M5 17h14a2 2 0 002-2V5a2 2 0 00-2-2H5a2 2 0 00-2 2v10a2 2 0 002 2z" />
            </svg>
            
            <!-- 悬停提示 (Desktop only) -->
            <span 
              class="hidden md:block absolute -bottom-8 left-1/2 -translate-x-1/2 px-2 py-1 text-xs rounded whitespace-nowrap opacity-0 group-hover:opacity-100 transition-opacity pointer-events-none"
              :class="'kawaii-menu-panel text-themed'"
            >
              {{ getThemeTooltip() }}
            </span>
          </button>

          <!-- 语言切换 -->
          <div ref="langMenuRef" class="relative">
            <button
              class="kawaii-header-icon relative group px-2 py-1.5 rounded transition-colors touch-target text-xs font-medium"
              :title="supportedLocales.find(item => item.code === locale)?.name"
              :aria-expanded="langMenuOpen" aria-controls="language-options"
              :aria-label="t('nav.toggleLanguage')"
              @click.stop="toggleLangMenu"
            >
              {{ getCurrentLocaleShort() }}
            </button>

            <!-- 语言下拉菜单 -->
            <Transition
              enter-active-class="transition ease-out duration-100"
              enter-from-class="transform opacity-0 scale-95"
              enter-to-class="transform opacity-100 scale-100"
              leave-active-class="transition ease-in duration-75"
              leave-from-class="transform opacity-100 scale-100"
              leave-to-class="transform opacity-0 scale-95"
            >
              <div 
                v-if="langMenuOpen" id="language-options"
                class="kawaii-menu-panel absolute right-0 mt-2 w-36 rounded-lg py-1 z-50 border"
              >
                <button
                  v-for="lang in supportedLocales"
                  :key="lang.code"
                  class="kawaii-menu-item w-full flex items-center justify-between px-3 py-2 text-sm transition-colors"
                  :class="{ 'is-active': locale === lang.code }"
                  @click="changeLocale(lang.code)"
                >
                  {{ lang.name }}
                  <svg v-if="locale === lang.code" class="w-4 h-4 text-green-500" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                    <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M5 13l4 4L19 7" />
                  </svg>
                </button>
              </div>
            </Transition>
          </div>

          <!-- 用户菜单 -->
          <div ref="userMenuRef" class="relative">
            <button
              class="kawaii-header-icon nimbus-userpill flex items-center gap-2 px-2 py-1 rounded transition-colors cursor-pointer"
              :aria-label="t('consoleUX.account') + ' · ' + (authStore.user?.username || '')"
              :aria-expanded="userMenuOpen" aria-controls="account-options"
              @click.stop="toggleUserMenu"
            >
              <UserAvatar 
                :username="authStore.user?.username || ''" 
                :email="authStore.user?.email"
                :avatar-style="authStore.user?.avatarStyle || 'bigSmile'"
                :size="28"
              />
              <span class="hidden sm:block max-w-[10rem] truncate text-sm text-themed">{{ authStore.user?.username }}</span>
              <svg class="hidden sm:block w-4 h-4 transition-transform text-themed-muted" :class="userMenuOpen ? 'rotate-180' : ''" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M19 9l-7 7-7-7" />
              </svg>
            </button>
            
            <!-- 下拉菜单 -->
            <Transition
              enter-active-class="transition ease-out duration-100"
              enter-from-class="transform opacity-0 scale-95"
              enter-to-class="transform opacity-100 scale-100"
              leave-active-class="transition ease-in duration-75"
              leave-from-class="transform opacity-100 scale-100"
              leave-to-class="transform opacity-0 scale-95"
            >
              <div 
                v-if="userMenuOpen" id="account-options"
                class="kawaii-menu-panel absolute right-0 mt-2 w-48 rounded-lg py-1 z-50 border"
              >
                <button
                  class="kawaii-menu-item w-full flex items-center gap-3 px-4 py-2.5 text-sm transition-colors"
                  @click="navigateTo(accountProfilePath)"
                >
                  <svg class="w-4 h-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                    <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M16 7a4 4 0 11-8 0 4 4 0 018 0zM12 14a7 7 0 00-7 7h14a7 7 0 00-7-7z" />
                  </svg>
                  {{ $t('userMenu.profile') }}
                </button>
                <button
                  v-if="!isAdminEntry"
                  class="kawaii-menu-item w-full flex items-center gap-3 px-4 py-2.5 text-sm transition-colors"
                  @click="navigateTo(accountInstancesPath)"
                >
                  <svg class="w-4 h-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                    <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M5 12h14M5 12a2 2 0 01-2-2V6a2 2 0 012-2h14a2 2 0 012 2v4a2 2 0 01-2 2M5 12a2 2 0 00-2 2v4a2 2 0 002 2h14a2 2 0 002-2v-4a2 2 0 00-2-2" />
                  </svg>
                  {{ $t('userMenu.myInstances') }}
                </button>
                <div class="my-1 border-t border-themed"></div>
                <button
                  class="kawaii-menu-item w-full flex items-center gap-3 px-4 py-2.5 text-sm text-red-500 transition-colors"
                  @click="handleLogout"
                >
                  <svg class="w-4 h-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                    <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M17 16l4-4m0 0l-4-4m4 4H7m6 4v1a3 3 0 01-3 3H6a3 3 0 01-3-3V7a3 3 0 013-3h4a3 3 0 013 3v1" />
                  </svg>
                  {{ $t('userMenu.logout') }}
                </button>
              </div>
            </Transition>
          </div>
        </div>
      </header>

      <!-- 页面内容 -->
      <main ref="workspace" class="kawaii-workspace nimbus-workspace min-h-0 flex-1 px-3 sm:px-4 md:px-6 xl:px-10 py-4 md:py-6" :class="[isSplitPane ? 'overflow-hidden' : 'overflow-auto', mobileMenuOpen && 'max-md:!overflow-hidden']">
        <div class="w-full mx-auto" :class="isSplitPane ? 'h-full' : 'max-w-[1680px]'">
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
  padding: env(safe-area-inset-top,0px) env(safe-area-inset-right,0px) 0 env(safe-area-inset-left,0px);
}

@media (max-width: 767px) {
  .nimbus-workspace {
    padding-bottom: calc(1rem + env(safe-area-inset-bottom, 0px));
  }
}

/* ============================================================
   Nimbus topbar — translucent blurred console header + clean
   34px icon buttons with indigo hover. Colors from CSS tokens.
   ============================================================ */

.kawaii-topbar.nimbus-topbar {
  position: sticky;
  top: 0;
  z-index: 40;
  background: color-mix(in srgb, var(--kawaii-surface) 72%, transparent) !important;
  backdrop-filter: blur(14px) saturate(1.4) !important;
  -webkit-backdrop-filter: blur(14px) saturate(1.4) !important;
  box-shadow: none !important;
  border-color: var(--kawaii-line) !important;
}

/* Icon buttons — covers direct topbar buttons + child components
   (e.g. NotificationBell) that carry the shared .kawaii-header-icon class */
.kawaii-topbar :deep(.kawaii-header-icon) {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  height: 36px;
  min-width: 36px;
  padding: 0 7px;
  border-radius: var(--radius-ui);
  border: 1px solid transparent;
  color: var(--kawaii-muted) !important;
  transition: color 160ms ease, background-color 160ms ease, border-color 160ms ease;
}

.kawaii-topbar :deep(.kawaii-header-icon:hover) {
  color: var(--kawaii-text) !important;
  border-color: transparent !important;
  background: color-mix(in srgb, var(--kawaii-primary) 10%, transparent) !important;
}

/* Account chip keeps avatar + name; resting hairline border, indigo glow on hover */
.kawaii-topbar :deep(.nimbus-userpill) {
  gap: 8px;
  padding: 0 10px 0 6px;
  border-color: var(--kawaii-line) !important;
  color: var(--kawaii-text) !important;
  transition: color 160ms ease, background-color 160ms ease, border-color 160ms ease, box-shadow 160ms ease;
}

.kawaii-topbar :deep(.nimbus-userpill:hover) {
  border-color: color-mix(in srgb, var(--kawaii-primary) 45%, transparent) !important;
  background: color-mix(in srgb, var(--kawaii-primary) 7%, transparent) !important;
  color: var(--kawaii-text) !important;
  box-shadow:
    0 0 0 1px color-mix(in srgb, var(--kawaii-primary) 22%, transparent),
    0 4px 18px -8px color-mix(in srgb, var(--kawaii-primary) 45%, transparent) !important;
}

@media (prefers-reduced-motion: reduce) {
  .kawaii-topbar :deep(.kawaii-header-icon),
  .kawaii-topbar :deep(.nimbus-userpill) {
    transition: none;
  }
}
@media (max-width: 767px), (pointer: coarse) {
  .kawaii-topbar :deep(.kawaii-header-icon) { min-width: 44px; min-height: 44px; }
}
@media (max-width: 639px) {
  .kawaii-topbar :deep(.header-terminal) { display: none; }
  .kawaii-topbar { gap: 4px; padding-inline: 8px; }
  .kawaii-topbar :deep(.nimbus-userpill) { padding-inline: 5px; }
  .kawaii-topbar .search-trigger { flex-shrink: 0; }
}
@media (max-width: 359px) {
  .nimbus-topbar img { display: none; }
}
#account-options, #language-options {
  max-height: calc(100dvh - 4.5rem - env(safe-area-inset-bottom, 0px));
  overflow-y: auto;
}
</style>
