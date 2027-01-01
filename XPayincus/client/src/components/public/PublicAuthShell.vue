<script setup lang="ts">
import { computed } from 'vue'
import { RouterLink } from 'vue-router'
import { useI18n } from 'vue-i18n'
import {
  ArrowUpRight, Boxes, CircleDollarSign, Globe2, KeyRound, LogIn, Mail,
  Server, ShieldCheck, UserPlus, Users
} from 'lucide-vue-next'
import LanguageSelector from '@/components/LanguageSelector.vue'
import ThemeSelector from '@/components/ThemeSelector.vue'
import { useBrand } from '@/composables/useBrand'
import { isAdminEntry, marketPath } from '@/utils/app-paths'

defineProps<{
  title: string
  kind: 'login' | 'register' | 'forgot' | 'admin'
  contactEmailHref?: string | null
}>()

const brand = useBrand()
const { t } = useI18n()
const headingIcons = { login: LogIn, register: UserPlus, forgot: KeyRound, admin: ShieldCheck }

// The admin build omits the storefront dictionary and has its own navigation.
const highlights = computed(() => isAdminEntry
  ? [
      { icon: Server, label: t('nav.hosts') },
      { icon: Users, label: t('nav.users') },
      { icon: ShieldCheck, label: t('nav.operations') }
    ]
  : [
      { icon: Globe2, label: t('auth.access.locations') },
      { icon: Boxes, label: t('auth.access.types') },
      { icon: CircleDollarSign, label: t('auth.access.pricing') }
    ])
</script>

<template>
  <div class="access-page flex flex-col px-4 sm:px-8">
    <header class="mx-auto flex w-full max-w-7xl items-center justify-between gap-3 pt-[max(1rem,env(safe-area-inset-top))] sm:pt-6">
      <component
        :is="isAdminEntry ? 'div' : RouterLink"
        v-bind="isAdminEntry ? {} : { to: '/' }"
        class="flex min-h-11 min-w-0 items-center gap-2 text-lg font-semibold"
      >
        <img :src="brand.brandLogoUrl" alt="" class="h-8 w-8 shrink-0 rounded-md object-contain" />
        <span class="truncate">{{ brand.brandName }}</span>
      </component>
      <div class="flex shrink-0 items-center gap-1">
        <a
          v-if="contactEmailHref"
          :href="contactEmailHref"
          class="inline-flex h-9 w-9 items-center justify-center rounded-md hover:bg-themed-hover"
          :title="t('auth.contactEmail')"
          :aria-label="t('auth.contactEmail')"
        >
          <Mail :size="16" aria-hidden="true" />
        </a>
        <LanguageSelector />
        <ThemeSelector />
      </div>
    </header>

    <main
      class="mx-auto grid w-full min-w-0 max-w-6xl flex-1 grid-cols-1 items-center gap-14 py-10 pb-[max(2.5rem,env(safe-area-inset-bottom))] lg:grid-cols-[minmax(0,1.05fr)_minmax(0,1fr)]"
      :class="kind === 'register' ? 'lg:content-center lg:items-start lg:pt-8' : 'lg:py-16'"
    >
      <section class="access-panel mx-auto w-full min-w-0 max-w-[500px] px-4 py-6 sm:p-10" aria-labelledby="access-title">
        <div class="mb-6 space-y-2">
          <h1 id="access-title" class="flex items-center gap-3 text-2xl font-semibold tracking-tight sm:text-3xl">
            <span class="access-icon h-10 w-10 sm:h-12 sm:w-12">
              <component :is="headingIcons[kind]" class="h-5 w-5 sm:h-6 sm:w-6" aria-hidden="true" />
            </span>
            {{ title }}
          </h1>
          <div v-if="$slots.subtitle" class="space-y-1 text-sm leading-relaxed text-themed-muted">
            <slot name="subtitle" />
          </div>
        </div>
        <slot />
      </section>

      <aside class="hidden min-w-0 lg:order-first lg:block" :class="{ 'lg:pt-10': kind === 'register' }">
        <p class="mb-6 text-sm font-medium text-[var(--primary)]">
          {{ isAdminEntry ? brand.brandName : brand.brandSubtitle }}
        </p>
        <h2 class="max-w-lg text-5xl font-semibold leading-[1.15] tracking-tight">
          <template v-if="isAdminEntry">
            {{ t('common.adminPanel') }}<br />
            <span class="text-[var(--primary)]">Incus VPS</span>
          </template>
          <template v-else>
            {{ t('auth.access.heading') }}<br />
            <span class="text-[var(--primary)]">{{ t('auth.access.service') }}</span>
          </template>
        </h2>
        <p class="mt-6 max-w-md text-base leading-8 text-themed-muted">
          {{ isAdminEntry ? brand.brandSubtitle : t('auth.access.description') }}
        </p>
        <ul class="mt-10 space-y-5">
          <li v-for="item in highlights" :key="item.label" class="flex items-center gap-4 text-sm font-medium">
            <span class="access-icon h-12 w-12"><component :is="item.icon" :size="20" aria-hidden="true" /></span>
            {{ item.label }}
          </li>
        </ul>
        <RouterLink v-if="!isAdminEntry" :to="marketPath()" class="mt-8 inline-flex min-h-8 items-center gap-1.5 text-sm font-medium text-[var(--primary)] underline-offset-4 hover:underline">
          {{ t('publicSite.actions.browseProducts') }}
          <ArrowUpRight :size="16" aria-hidden="true" />
        </RouterLink>
      </aside>
    </main>
  </div>
</template>

<style scoped>
.access-page {
  min-height: 100vh;
  min-height: 100svh;
  color: var(--foreground);
  background: radial-gradient(ellipse at top left, color-mix(in srgb, var(--primary) 9%, transparent), transparent 60%), var(--background);
  overflow-wrap: anywhere;
}

.access-panel {
  border: 1px solid color-mix(in srgb, var(--border) 70%, transparent);
  border-radius: var(--radius);
  background: var(--card);
  box-shadow: var(--surface-shadow);
}

.access-icon {
  display: inline-grid;
  flex: none;
  place-items: center;
  border-radius: var(--radius);
  background: color-mix(in srgb, var(--primary) 10%, transparent);
  color: var(--primary);
}

/* Keep public form controls distinct from the compact console and dialog controls. */
.access-panel :deep(.input),
.access-panel :deep(.auth-control) {
  min-height: 50px;
  min-width: 0;
  border-radius: var(--radius);
  padding-inline: 1rem;
  font-size: 1rem;
  line-height: 1.5rem;
}

.access-panel :deep(.input) {
  height: 50px;
}

.access-panel :deep(select.input) {
  padding-inline-end: 2rem;
}

.access-panel :deep(.auth-control) {
  width: 100%;
  gap: 0.5rem;
  white-space: normal;
  overflow-wrap: anywhere;
}

.access-panel :deep(.auth-label) {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 0.5rem;
  margin-bottom: 0.5rem;
  color: var(--foreground);
  font-size: 0.875rem;
  line-height: 1.25rem;
  font-weight: 500;
}

.access-panel :deep(.auth-hint) {
  margin-top: 0.375rem;
  font-size: 0.8125rem;
  color: var(--muted-foreground);
}

.access-panel :deep(.auth-link) {
  font-size: 0.875rem;
  color: var(--primary);
  font-weight: 500;
  text-decoration: underline;
  text-underline-offset: 4px;
}

.access-panel :deep(.auth-link:hover) {
  text-decoration-thickness: 2px;
}

.access-panel :deep(.auth-alert),
.access-panel :deep(.auth-note) {
  --notice: var(--destructive);
  display: flex;
  gap: 0.5rem;
  padding: 0.75rem;
  border: 1px solid color-mix(in srgb, var(--notice) 24%, transparent);
  border-radius: var(--radius);
  background-color: color-mix(in srgb, var(--notice) 8%, transparent);
  color: var(--notice);
  font-size: 0.875rem;
}

.access-panel :deep(.auth-note) {
  --notice: var(--success);
}

.access-panel :deep(.auth-divider) {
  display: flex;
  align-items: center;
  gap: 0.75rem;
  color: var(--muted-foreground);
  font-size: 0.875rem;
}

.access-panel :deep(.auth-divider::before),
.access-panel :deep(.auth-divider::after) {
  content: '';
  height: 1px;
  flex: 1;
  background: var(--border);
}

.access-panel :deep(.auth-challenge:focus-visible) {
  outline: 2px solid var(--ring);
  outline-offset: 3px;
  border-radius: var(--radius);
}

.access-panel :deep(.turnstile-status-row) {
  flex-wrap: wrap;
}

@media (pointer: coarse), (max-width: 767px) {
  .access-page header :deep(.preference-trigger),
  .access-page header > div > a {
    min-height: 2.75rem;
    min-width: 2.75rem;
  }
}
</style>
