<script setup lang="ts">
import { computed, ref } from 'vue'
import { useRoute } from 'vue-router'
import PublicSiteFooter from '@/components/public/PublicSiteFooter.vue'
import PublicSiteHeader from '@/components/public/PublicSiteHeader.vue'

const route = useRoute()
const content = ref<HTMLElement>()

const authRouteNames = new Set(['login', 'register', 'forgot-password'])

const isAuthPage = computed(() => authRouteNames.has(String(route.name || '')))
</script>

<template>
  <div class="kawaii-public-shell flex min-h-screen flex-col text-themed">
    <a class="skip-link" href="#public-content" @click.prevent="content?.focus()">{{ $t('catalogUX.skipContent') }}</a>
    <PublicSiteHeader />

    <main ref="content" id="public-content" tabindex="-1" class="relative flex min-w-0 flex-1 flex-col" :class="{ 'below-header': route.name !== 'portal' }">
      <div
        v-if="isAuthPage"
        class="mx-auto flex w-full max-w-7xl flex-1 items-center justify-center px-4 py-10 sm:px-6 sm:py-14 lg:px-8"
      >
        <slot />
      </div>
      <slot v-else />
    </main>

    <PublicSiteFooter v-if="!isAuthPage" />
  </div>
</template>

<style scoped>
.kawaii-public-shell {
  --site-header-height: 4rem;
  --site-gutter: clamp(0px, (100vw - 64rem) * .18, min(4vw, 6rem));
}
@media (min-width: 1024px) {
  .kawaii-public-shell { --site-header-height: 4.75rem; }
}
.kawaii-public-shell :deep(.public-frame) {
  --gutter: var(--site-gutter);
  min-width: 0;
  width: 100%;
  max-width: 120rem;
  margin-inline: auto;
  padding-left: max(var(--gutter), env(safe-area-inset-left, 0px));
  padding-right: max(var(--gutter), env(safe-area-inset-right, 0px));
}
.kawaii-public-shell :deep(.public-content) { --gutter: max(1rem, var(--site-gutter)); }
.below-header { padding-top: var(--site-header-height); }
#public-content { scroll-margin-top: var(--site-header-height); }
.skip-link {
  position: fixed;
  z-index: 60;
  left: 1rem;
  top: 1rem;
  transform: translateY(-200%);
  background-color: var(--card);
  color: var(--foreground);
  padding: .5rem 1rem;
  border-radius: var(--radius);
}
.skip-link:focus { transform: none; }
</style>
