<script setup lang="ts">
import { computed, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import { Moon, Sun } from 'lucide-vue-next'
import { useThemeStore } from '@/stores/theme'
import PreferenceMenu from './PreferenceMenu.vue'

const { t } = useI18n()
const theme = useThemeStore()
const menu = ref<InstanceType<typeof PreferenceMenu>>()
const modes = computed(() => [
  { value: 'light', label: t('theme.light'), select: () => theme.setTheme('light') },
  { value: 'dark', label: t('theme.dark'), select: () => theme.setTheme('dark') },
  { value: 'system', label: t('theme.system'), select: () => theme.setTheme('system') }
])
defineExpose({ closePanel: (restore = false) => menu.value?.closePanel(restore) })
</script>

<template>
  <PreferenceMenu ref="menu" class="theme-selector" :label="t('nav.toggleTheme')" :value="theme.mode" :options="modes">
    <Moon v-if="theme.isDark" :size="19" aria-hidden="true" />
    <Sun v-else :size="19" aria-hidden="true" />
  </PreferenceMenu>
</template>
