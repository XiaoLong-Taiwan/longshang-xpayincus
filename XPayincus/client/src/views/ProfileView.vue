<script setup lang="ts">
/**
 * ProfileView - 用户设置页面
 * 
 * 已拆分为以下子组件：
 * - AccountSection: 账户信息和配额显示、API Keys
 * - PasswordSection: 密码修改
 * - TwoFactorSection: 双因素认证 (2FA)
 * - OAuthSection: OAuth 账号绑定
 * - TelegramBindingSection: Telegram 绑定
 * - SSHKeysSection: SSH 公钥管理（仅普通用户）
 * - NotificationSection: 通知渠道管理
 * - LoginHistorySection: 登录历史记录
 * 
 * 注意：账户余额已移至独立的 WalletView 页面
 */
import { ref, computed, nextTick, onMounted, watch } from 'vue'
import { useRoute } from 'vue-router'
import { Bell, CircleUser, History, KeyRound, Link2, Send, Settings2, ShieldCheck, Terminal } from 'lucide-vue-next'
import { useI18n } from 'vue-i18n'
import { profilePath } from '@/utils/app-paths'
import { useAuthStore } from '@/stores/auth'
import { useReveal } from '@/composables/useReveal'
import AccountSection from '@/components/profile/AccountSection.vue'
import PasswordSection from '@/components/profile/PasswordSection.vue'
import TwoFactorSection from '@/components/profile/TwoFactorSection.vue'
import OAuthSection from '@/components/profile/OAuthSection.vue'
import TelegramBindingSection from '@/components/profile/TelegramBindingSection.vue'
import SSHKeysSection from '@/components/profile/SSHKeysSection.vue'
import NotificationSection from '@/components/profile/NotificationSection.vue'
import LoginHistorySection from '@/components/profile/LoginHistorySection.vue'

// 为 KeepAlive include 匹配定义组件名称（必须在所有 import 之后）
defineOptions({ name: 'ProfileView' })

const authStore = useAuthStore()
const route = useRoute()
const { t } = useI18n()
const twoFactor = ref<boolean>()
const sections = computed(() => [
  { id: 'account', icon: CircleUser, label: t('profile.account.title') },
  { id: 'password', icon: KeyRound, label: t('profile.password.title') },
  { id: 'security', icon: ShieldCheck, label: t('profile.twoFactorAuth.title') },
  { id: 'oauth', icon: Link2, label: t('profile.oauth.title') },
  { id: 'telegram', icon: Send, label: t('profile.telegramBinding.title') },
  ...(!authStore.isAdmin ? [{ id: 'ssh', icon: Terminal, label: t('profile.sshKeys.title') }] : []),
  { id: 'notifications', icon: Bell, label: t('profile.notifications.title') },
  { id: 'history', icon: History, label: t('profile.loginHistory.title') }
])
async function focusSection() {
  if (route.path !== profilePath()) return
  const id = route.hash.slice(1)
  if (!sections.value.some(section => section.id === id)) return
  await nextTick()
  const target = document.getElementById(id)
  target?.focus({ preventScroll: true })
  target?.scrollIntoView({ block: 'start' })
}
onMounted(focusSection)
watch(() => [route.path, route.hash], focusSection, { flush: 'post' })

const revealRoot = ref<HTMLElement | null>(null)
useReveal(revealRoot)
</script>

<template>
  <div ref="revealRoot" class="kawaii-page profile-settings mx-auto w-full min-w-0 max-w-6xl">
    <h1 data-reveal class="mb-5 flex items-center gap-3 text-xl font-semibold tracking-tight sm:mb-6 sm:text-2xl">
      <span class="profile-icon"><Settings2 :size="18" aria-hidden="true" /></span>
      {{ $t('nav.settings') }}
    </h1>

    <div class="grid min-w-0 grid-cols-1 items-start gap-5 sm:gap-6 xl:grid-cols-[15rem_minmax(0,1fr)]">
      <nav class="profile-index card grid grid-cols-2 gap-1 p-2 sm:grid-cols-3 xl:sticky xl:top-5 xl:grid-cols-1" :aria-label="t('serviceUX.sectionIndex')">
        <RouterLink
          v-for="section in sections"
          :key="section.id"
          :to="{ path: profilePath(), hash: '#' + section.id }"
          :aria-current="route.hash === '#' + section.id ? 'location' : undefined"
          class="profile-link"
          @click="route.hash === '#' + section.id && focusSection()"
        >
          <component :is="section.icon" :size="16" class="shrink-0" aria-hidden="true" />
          <span>
            {{ section.label }}
            <span v-if="section.id === 'security' && twoFactor === false" class="text-xs text-[var(--warning)]"> · {{ t('serviceUX.incomplete') }}</span>
          </span>
        </RouterLink>
      </nav>
      <div class="profile-sections flex min-w-0 flex-col gap-5 sm:gap-6">
        <section id="account" data-reveal tabindex="-1"><AccountSection /></section>
        <section id="password" data-reveal tabindex="-1"><PasswordSection /></section>
        <section id="security" tabindex="-1"><TwoFactorSection @status="twoFactor = $event" /></section>
        <section id="oauth" tabindex="-1"><OAuthSection /></section>
        <section id="telegram" tabindex="-1"><TelegramBindingSection /></section>
        <section v-if="!authStore.isAdmin" id="ssh" tabindex="-1"><SSHKeysSection /></section>
        <section id="notifications" tabindex="-1"><NotificationSection /></section>
        <section id="history" tabindex="-1"><LoginHistorySection /></section>
      </div>
    </div>
  </div>
</template>

<style scoped>
.profile-settings {
  overflow-wrap: anywhere;
}

.profile-icon {
  display: inline-grid;
  place-items: center;
  width: 2.25rem;
  height: 2.25rem;
  border-radius: var(--radius);
  background: color-mix(in srgb, var(--primary) 10%, transparent);
  color: var(--primary);
}

@media (min-width: 1280px) {
  .profile-index {
    max-height: calc(100svh - var(--app-header-height) - 2.5rem);
    overflow-y: auto;
  }
}

.profile-link {
  display: flex;
  align-items: center;
  gap: 0.5rem;
  min-width: 0;
  min-height: 2rem;
  border-radius: var(--radius);
  padding: 0.375rem 0.5rem;
  color: var(--muted-foreground);
  font-size: 0.875rem;
  line-height: 1.25rem;
}

.profile-link:hover {
  background: var(--muted);
  color: var(--foreground);
}

.profile-link[aria-current] {
  background: color-mix(in srgb, var(--primary) 10%, transparent);
  color: var(--primary);
  font-weight: 500;
}

.profile-sections > section {
  min-width: 0;
  scroll-margin-top: 1.25rem;
  border-radius: var(--radius);
}

.profile-sections :deep(.profile-card) {
  padding: 1.5rem;
}

.profile-sections :deep(.profile-title) {
  color: var(--foreground);
  font-size: 1rem;
  line-height: 1.5rem;
  font-weight: 600;
  letter-spacing: -0.01em;
}

.profile-sections :deep(.profile-description) {
  margin-top: 0.25rem;
  font-size: 0.875rem;
  line-height: 1.25rem;
  color: var(--muted-foreground);
}

@media (max-width: 639px) {
  .profile-sections :deep(.profile-card) {
    padding: 1rem;
  }
}

@media (pointer: coarse), (max-width: 767px) {
  .profile-link {
    min-height: 2.75rem;
  }
}
</style>
