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
  { id: 'account', label: t('profile.account.title') },
  { id: 'password', label: t('profile.password.title') },
  { id: 'security', label: t('profile.twoFactorAuth.title') },
  { id: 'oauth', label: t('profile.oauth.title') },
  { id: 'telegram', label: t('profile.telegramBinding.title') },
  ...(!authStore.isAdmin ? [{ id: 'ssh', label: t('profile.sshKeys.title') }] : []),
  { id: 'notifications', label: t('profile.notifications.title') },
  { id: 'history', label: t('profile.loginHistory.title') }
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
  <div ref="revealRoot" class="kawaii-page nimbus-settings animate-fade-in">
    <div data-reveal class="nimbus-settings-head">
      <h1 class="nimbus-settings-title">{{ $t('nav.settings') }}</h1>
    </div>

    <div class="grid min-w-0 gap-5 xl:grid-cols-[13rem_minmax(0,1fr)]">
      <nav class="flex h-fit flex-wrap gap-2 xl:sticky xl:top-5 xl:flex-col" :aria-label="t('serviceUX.sectionIndex')">
        <RouterLink v-for="section in sections" :key="section.id" :to="{ path: profilePath(), hash: '#' + section.id }"
          :aria-current="route.hash === '#' + section.id ? 'location' : undefined"
          class="rounded-lg border border-themed px-3 py-2 text-sm hover:bg-themed-secondary"
          :class="{ 'font-semibold bg-themed-secondary': route.hash === '#' + section.id }"
          @click="route.hash === '#' + section.id && focusSection()">
          {{ section.label }}
          <span v-if="section.id === 'security' && twoFactor === false" class="text-amber-700 dark:text-amber-400"> · {{ t('serviceUX.incomplete') }}</span>
        </RouterLink>
      </nav>
      <div class="nimbus-settings-stack min-w-0">
        <section id="account" tabindex="-1"><AccountSection data-reveal /></section>
        <section id="password" tabindex="-1"><PasswordSection data-reveal /></section>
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
.nimbus-settings {
  max-width: 67rem;
  margin: 0 auto;
}

.nimbus-settings-head {
  padding-bottom: 1.25rem;
  margin-bottom: 1.5rem;
  border-bottom: 1px solid var(--kawaii-line);
}

.nimbus-settings-title {
  font-size: 1.35rem;
  font-weight: 650;
  letter-spacing: -0.02em;
  color: var(--kawaii-text);
  line-height: 1.2;
}

.nimbus-settings-stack > section {
  scroll-margin-top: 5rem;
}

.nimbus-settings-stack {
  display: flex;
  flex-direction: column;
  gap: 1.25rem;
}
</style>
