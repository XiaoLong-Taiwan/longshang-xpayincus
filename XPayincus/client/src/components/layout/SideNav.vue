<script setup lang="ts">
import { computed, ref, watch, type Component } from 'vue'
import {
  Activity, ArrowLeftRight, Bell, BookOpen, ChartColumn, ChevronDown, CircleHelp, CircleUserRound,
  Coins, CreditCard, Database, Download, FileText, Gift, House, KeyRound, Mail, Package, Puzzle,
  Search, Server, Settings, Sparkles, SquareTerminal, Ticket, UsersRound, Wallet, X
} from 'lucide-vue-next'
import { useRoute, RouterLink } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { useAuthStore } from '@/stores/auth'
import { useConfigStore } from '@/stores/config'
import { useBrand } from '@/composables/useBrand'
import { isAdminEntry, navMenuItems, type MenuItem } from '@/config/side-nav-items'
import { dashboardPath } from '@/utils/app-paths'

const { t } = useI18n()

const navIcons: Record<string, Component> = {
  home: House,
  server: Server,
  settings: CircleUserRound,
  users: UsersRound,
  database: Database,
  package: Package,
  key: KeyRound,
  image: Download,
  book: BookOpen,
  help: CircleHelp,
  bell: Bell,
  logs: FileText,
  chart: ChartColumn,
  transfer: ArrowLeftRight,
  terminal: SquareTerminal,
  puzzle: Puzzle,
  ticket: Ticket,
  card: CreditCard,
  wallet: Wallet,
  coin: Coins,
  gift: Gift,
  sparkles: Sparkles,
  pulse: Activity,
  cog: Settings
}

interface Props {
  collapsed?: boolean
  mobileOpen?: boolean
}

const props = defineProps<Props>()
const emit = defineEmits<{
  'update:mobileOpen': [value: boolean]
  closeMobile: []
}>()

const route = useRoute()
const authStore = useAuthStore()
const configStore = useConfigStore()
const brand = useBrand()
void configStore.loadPublicConfig()


const footerEmailHref = computed(() => {
  const email = configStore.footerContactEmail?.trim()
  if (!email) return null
  return email.startsWith('mailto:') ? email : `mailto:${email}`
})

const footerTelegramLink = computed(() => {
  const link = configStore.footerTelegramLink?.trim()
  return link || null
})

const navLabelFallbacks: Record<string, string> = {
  'nav.billing': '计费'
}

function getNavLabel(item: MenuItem): string {
  if (!item.label) return ''
  const translated = t(item.label)
  if (translated && translated !== item.label) return translated
  if (navLabelFallbacks[item.label]) return navLabelFallbacks[item.label]
  return item.label.split('.').pop() || item.label
}

const hiddenExpandMenuNames = new Set(['my-hosts', 'my-packages', 'hosting-wallet'])
const hiddenWhenTicketDisabledMenuNames = new Set(['tickets'])
const collapsibleGroupLabels = new Set(['admin.system.title', 'nav.operations', 'nav.billing', 'nav.resources', 'nav.system'])
const collapsedGroupLabels = ref(new Set(['admin.system.title', 'nav.operations', 'nav.billing', 'nav.resources', 'nav.system']))
const navDashboardPath = dashboardPath()
// Keep the shared sidebar free of a literal admin-only route marker in the customer bundle.
const adminBillingPath = `/${['admin', 'billing'].join('/')}`
const shouldHideHostingFeature = computed(() =>
  !authStore.isAdmin && authStore.user?.canAccessHostingFeature === false
)

const menuItems = computed<MenuItem[]>(() => {
  let baseItems = [...navMenuItems]

  if (!isAdminEntry && !configStore.ticketEnabled) {
    baseItems = baseItems.filter(item => !item.name || !hiddenWhenTicketDisabledMenuNames.has(item.name))
  }

  if (!shouldHideHostingFeature.value) {
    return baseItems
  }

  return baseItems.filter(item => {
    if (item.divider && (item.label === 'nav.expand' || item.label === 'nav.resources')) {
      return false
    }

    return !item.name || !hiddenExpandMenuNames.has(item.name)
  })
})

const activeGroupLabels = computed(() => {
  const activeGroups = new Set<string>()
  let currentGroup = ''
  for (const item of menuItems.value) {
    if (item.divider) {
      currentGroup = item.label || ''
      continue
    }
    if (currentGroup && isActive(item)) {
      activeGroups.add(currentGroup)
    }
  }
  return activeGroups
})

const navigationGroups = computed(() => {
  const groups: Array<{ id: string; heading?: MenuItem; links: MenuItem[] }> = []
  for (const item of menuItems.value) {
    if (item.divider || !groups.length) {
      groups.push({ id: 'nav-section-' + groups.length, heading: item.divider ? item : undefined, links: [] })
    }
    if (!item.divider) groups[groups.length - 1].links.push(item)
  }
  return groups.filter(group => group.links.length)
})

function isGroupCollapsed(label?: string): boolean {
  if (!label || activeGroupLabels.value.has(label)) return false
  return collapsibleGroupLabels.has(label) && collapsedGroupLabels.value.has(label)
}

function toggleGroup(label?: string): void {
  if (!label || !collapsibleGroupLabels.has(label)) return
  const next = new Set(collapsedGroupLabels.value)
  if (next.has(label)) {
    next.delete(label)
  } else {
    next.add(label)
  }
  collapsedGroupLabels.value = next
}

// Select the most specific visible route, keeping detail pages under their list.
const activePath = computed(() => {
  let match = ''
  for (const { path } of menuItems.value) {
    if (path && path.length > match.length && (route.path === path || route.path.startsWith(path + '/'))) match = path
  }
  return match
})

function isActive(item: MenuItem): boolean {
  if (item.name === 'dashboard') return route.path === navDashboardPath
  if (item.name === 'admin-payment-providers') {
    return route.path === adminBillingPath && route.query.tab === 'paymentProviders'
  }
  if (item.name === 'admin-billing' && route.path === adminBillingPath && route.query.tab === 'paymentProviders') return false
  if (!item.path) return false
  return activePath.value === item.path
}

const searchOpen = ref(false)
const term = ref('')
const recent = ref<string[]>([])
watch(() => authStore.user?.id, () => { recent.value = []; searchOpen.value = false })
watch(() => route.path, path => {
  if (menuItems.value.some(item => item.path === path)) {
    recent.value = [path, ...recent.value.filter(value => value !== path)].slice(0, 5)
  }
  searchOpen.value = false
}, { immediate: true })
const matches = computed(() => {
  const query = term.value.trim().toLocaleLowerCase()
  const allowed = menuItems.value.filter(item => item.path && !item.divider)
  if (!query) return allowed
  return allowed.filter(item => getNavLabel(item).toLocaleLowerCase().includes(query) ||
    item.path?.toLowerCase().includes(query))
})
const recentItems = computed(() => recent.value.flatMap(path => matches.value.filter(item => item.path === path)))
function openSearch() {
  term.value = ''
  searchOpen.value = true
}
function dismissSearch() {
  if (!searchOpen.value) return false
  searchOpen.value = false
  return true
}
defineExpose({ openSearch, dismissSearch })

function handleLinkClick() {
  // 点击链接时关闭移动端抽屉
  if (props.mobileOpen) {
    emit('closeMobile')
  }
}

</script>

<template>
  <Teleport to="body">
    <div v-if="searchOpen" class="modal-overlay" @click.self="dismissSearch">
      <section v-dialog-focus class="modal-content max-w-lg p-4" aria-labelledby="nav-search-title" @keydown.esc.stop.prevent="dismissSearch">
        <div class="flex items-center justify-between gap-3 mb-3">
          <h2 id="nav-search-title" class="flex items-center gap-2 font-semibold">
            <Search :size="16" aria-hidden="true" />{{ t('consoleUX.search') }}
          </h2>
          <button type="button" class="btn-ghost btn-sm" @click="dismissSearch">{{ t('common.close') }}</button>
        </div>
        <input v-model="term" autofocus type="search" class="input w-full" :aria-label="t('consoleUX.search')"
          autocomplete="off" :placeholder="t('consoleUX.search')" @keydown.enter.prevent="matches[0]?.path && $router.push(matches[0].path).then(dismissSearch)" />
        <div v-if="!term.trim() && recentItems.length" class="mt-3">
          <h3 class="text-xs text-themed-muted">{{ t('consoleUX.recent') }}</h3>
          <div class="flex flex-wrap gap-1 mt-1">
            <RouterLink v-for="item in recentItems" :key="item.path" class="btn-secondary btn-sm" :to="item.path!" @click="dismissSearch">{{ getNavLabel(item) }}</RouterLink>
          </div>
        </div>
        <nav class="mt-3 max-h-[48dvh] space-y-1 overflow-y-auto overscroll-contain p-1" :aria-label="t('consoleUX.search')">
          <RouterLink v-for="item in matches" :key="item.path" class="nimbus-nav-item" :to="item.path!" @click="dismissSearch">
            <component :is="navIcons[item.icon || ''] || FileText" :size="16" aria-hidden="true" />
            {{ getNavLabel(item) }}
          </RouterLink>
          <p v-if="!matches.length" role="status" class="py-4 text-sm">{{ t('consoleUX.noMatches') }}</p>
        </nav>
      </section>
    </div>
  </Teleport>
  <!-- Mobile: Backdrop -->
  <Teleport to="body">
    <Transition
      enter-active-class="transition-opacity duration-200"
      leave-active-class="transition-opacity duration-200"
      enter-from-class="opacity-0"
      leave-to-class="opacity-0"
    >
      <div
        v-if="mobileOpen"
        class="fixed inset-0 bg-black/50 z-40 md:hidden"
        @click="emit('closeMobile')"
      ></div>
    </Transition>
  </Teleport>

  <!-- Sidebar -->
  <aside
    id="console-side-nav"
    v-dialog-focus="!!mobileOpen"
    :aria-label="t('nav.openMenu')"
    @keydown.esc.stop="mobileOpen && emit('closeMobile')"
    :class="[
      'kawaii-sidebar nimbus-sidebar shrink-0 flex min-h-0 flex-col transition-all duration-200 border-r z-50',
      // 移动端：mobileOpen 为 true 时显示，否则隐藏；桌面端始终显示 (md:flex)
      mobileOpen ? 'flex' : 'hidden md:flex',
      collapsed ? 'md:w-11' : 'md:w-56',
      'w-[17rem] max-md:max-w-[calc(100%-3rem)]',
      // 位置
      'md:relative fixed inset-y-0 left-0',
      // 滑动动画的 transform
      mobileOpen ? 'translate-x-0' : '-translate-x-full md:translate-x-0',
      collapsed && !mobileOpen ? 'is-collapsed' : ''
    ]"
  >
    <div v-if="mobileOpen" class="flex shrink-0 items-center gap-2 border-b border-themed px-3 py-2">
      <RouterLink :to="navDashboardPath" class="flex min-w-0 items-center gap-2 py-1" @click="handleLinkClick">
        <img :src="brand.brandLogoUrl" alt="" class="h-7 w-7 shrink-0 rounded-md object-cover" />
        <span class="truncate font-medium">{{ brand.brandName }}</span>
      </RouterLink>
      <button type="button" autofocus class="ms-auto inline-flex h-11 w-11 shrink-0 items-center justify-center rounded-md"
        :aria-label="t('common.close')" @click="emit('closeMobile')">
        <X :size="18" aria-hidden="true" />
      </button>
    </div>

    <!-- 导航菜单 -->
    <nav class="nimbus-nav min-h-0 flex-1 overflow-y-auto overscroll-contain" :aria-label="t('nav.openMenu')">
      <template v-for="group in navigationGroups" :key="group.id">
        <!-- 分组标签 / 分隔线 -->
        <div v-if="group.heading" class="nimbus-group-row">
          <button
            v-if="(!collapsed || mobileOpen) && group.heading.label && collapsibleGroupLabels.has(group.heading.label) && !activeGroupLabels.has(group.heading.label)"
            :aria-controls="group.id"
            :aria-expanded="!isGroupCollapsed(group.heading.label)"
            class="nimbus-group-label"
            type="button"
            @click="toggleGroup(group.heading.label)"
          >
            <span>{{ getNavLabel(group.heading) }}</span>
            <ChevronDown :size="15" aria-hidden="true" class="shrink-0 transition-transform"
              :class="{ '-rotate-90': isGroupCollapsed(group.heading.label) }" />
          </button>
          <h2 v-else-if="!collapsed || mobileOpen" class="nimbus-group-label">{{ getNavLabel(group.heading) }}</h2>
          <div
            v-else
            class="nimbus-hairline"
          ></div>
        </div>

        <div :id="group.id" v-show="(collapsed && !mobileOpen) || !isGroupCollapsed(group.heading?.label)"
          class="flex shrink-0 flex-col gap-1"
          :class="group.heading?.label === 'admin.system.title' ? 'nimbus-settings-links' : ''">
          <!-- 菜单项 -->
          <RouterLink
            v-for="item in group.links"
            :key="item.name || item.path"
            :to="item.path || '/'"
            :aria-label="getNavLabel(item)"
            :title="getNavLabel(item)"
            class="nimbus-nav-item"
            :class="[
              collapsed && !mobileOpen ? 'is-icon-only' : '',
              isActive(item) ? 'is-active' : ''
            ]"
            @click="handleLinkClick"
          >
            <component :is="navIcons[item.icon || ''] || FileText" :size="16" aria-hidden="true" />
            <span v-if="!collapsed || mobileOpen" class="nimbus-nav-label">{{ getNavLabel(item) }}</span>
          </RouterLink>
        </div>
      </template>
    </nav>

    <!-- 底部 -->
    <div
      v-if="(!collapsed || mobileOpen) && (footerEmailHref || footerTelegramLink)"
      class="nimbus-footer flex shrink-0 items-center justify-between gap-2 border-t px-3 py-2"
    >
      <div class="truncate text-xs font-medium text-themed-muted">{{ brand.brandName }}</div>
      <div class="flex items-center gap-1">
        <!-- 邮箱链接 -->
        <a
          v-if="footerEmailHref"
          :href="footerEmailHref"
          class="nimbus-footer-icon"
          title="Email" aria-label="Email"
          @click="handleLinkClick"
        >
          <Mail :size="16" aria-hidden="true" />
        </a>
        <!-- Telegram 链接 -->
        <a
          v-if="footerTelegramLink"
          :href="footerTelegramLink"
          target="_blank"
          rel="noopener noreferrer"
          class="nimbus-footer-icon"
          title="Telegram" aria-label="Telegram"
          @click="handleLinkClick"
        >
          <svg class="w-4 h-4" viewBox="0 0 24 24" fill="currentColor">
            <path d="M11.944 0A12 12 0 0 0 0 12a12 12 0 0 0 12 12 12 12 0 0 0 12-12A12 12 0 0 0 12 0a12 12 0 0 0-.056 0zm4.962 7.224c.1-.002.321.023.465.14a.506.506 0 0 1 .171.325c.016.093.036.306.02.472-.18 1.898-.962 6.502-1.36 8.627-.168.9-.499 1.201-.82 1.23-.696.065-1.225-.46-1.9-.902-1.056-.693-1.653-1.124-2.678-1.8-1.185-.78-.417-1.21.258-1.91.177-.184 3.247-2.977 3.307-3.23.007-.032.014-.15-.056-.212s-.174-.041-.249-.024c-.106.024-1.793 1.14-5.061 3.345-.48.33-.913.49-1.302.48-.428-.008-1.252-.241-1.865-.44-.752-.245-1.349-.374-1.297-.789.027-.216.325-.437.893-.663 3.498-1.524 5.83-2.529 6.998-3.014 3.332-1.386 4.025-1.627 4.476-1.635z" />
          </svg>
        </a>
      </div>
    </div>
  </aside>
</template>

<style scoped>
.kawaii-sidebar {
  background: var(--sidebar);
  border-color: var(--sidebar-border);
}

.nimbus-nav {
  padding: 0.75rem 0.625rem;
  scrollbar-width: thin;
}

.nimbus-group-row {
  padding: 0.75rem 0 0.25rem;
}

.nimbus-group-row:first-child {
  padding-top: 0;
}

.nimbus-group-label {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 0.5rem;
  min-height: 1.75rem;
  width: 100%;
  padding: 0.25rem 0.625rem;
  border-radius: var(--radius);
  font-size: 0.75rem;
  font-weight: 600;
  letter-spacing: 0.025em;
  text-transform: uppercase;
  text-align: start;
  color: var(--muted-foreground);
}

.nimbus-nav-item {
  display: flex;
  flex-shrink: 0;
  align-items: center;
  gap: 0.625rem;
  min-height: 2.25rem;
  padding: 0.375rem 0.625rem;
  border-radius: var(--radius);
  color: var(--foreground);
  font-size: 0.9375rem;
  line-height: 1.25;
  transition: background-color 150ms ease;
}

.nimbus-nav-item > svg {
  flex-shrink: 0;
}

.nimbus-nav-label {
  min-width: 0;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.nimbus-settings-links {
  margin-inline: 0.25rem;
  padding-left: 0.375rem;
  border-left: 1px solid var(--sidebar-border);
}

.nimbus-nav-item:hover,
.kawaii-sidebar button:hover,
.nimbus-footer-icon:hover {
  background: var(--accent);
  color: var(--foreground);
}

.nimbus-nav-item.is-active {
  background: var(--sidebar-accent);
}

.is-collapsed .nimbus-nav {
  padding-inline: 0.3125rem;
}

.is-collapsed .nimbus-settings-links {
  margin-inline: 0;
  padding-left: 0;
  border-left: 0;
}

.is-collapsed .nimbus-group-row:first-child {
  display: none;
}

.nimbus-hairline {
  height: 1px;
  margin: 0 0.375rem 0.5rem;
  background: var(--sidebar-border);
}

.nimbus-nav-item.is-icon-only {
  min-height: 2rem;
  justify-content: center;
  padding-inline: 0;
}

.nimbus-footer {
  border-color: var(--sidebar-border);
}

.nimbus-footer-icon {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  width: 2rem;
  height: 2rem;
  color: var(--muted-foreground);
  border-radius: var(--radius);
}

@media (max-width: 767px) {
  .nimbus-sidebar {
    padding: env(safe-area-inset-top) 0 env(safe-area-inset-bottom) env(safe-area-inset-left);
  }
}
@media (max-width: 767px), (pointer: coarse) {
  .nimbus-nav-item,
  .nimbus-nav-item.is-icon-only,
  button.nimbus-group-label,
  .nimbus-footer-icon {
    min-height: 2.75rem;
  }
  .nimbus-footer-icon { width: 2.75rem; }
}
@media (max-height: 480px) {
  .nimbus-footer { display: none; }
}
@media (prefers-reduced-motion: reduce) {
  .nimbus-sidebar, .nimbus-nav-item, .nimbus-group-label svg {
    transition: none;
  }
}
</style>
