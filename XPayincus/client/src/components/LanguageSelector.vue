<script setup lang="ts">
import { ref } from 'vue'
import { useI18n } from 'vue-i18n'
import { Languages } from 'lucide-vue-next'
import { setLocale, supportedLocales } from '@/locales'
import PreferenceMenu from './PreferenceMenu.vue'

const { t, locale } = useI18n()
const menu = ref<InstanceType<typeof PreferenceMenu>>()
const options = supportedLocales.map(({ code, name }) => ({
  value: code,
  label: name,
  lang: code,
  select: () => setLocale(code)
}))
defineExpose({ closePanel: (restore = false) => menu.value?.closePanel(restore) })
</script>

<template>
  <PreferenceMenu ref="menu" class="language-selector" :label="t('nav.toggleLanguage')" :value="locale" :options="options">
    <Languages :size="19" aria-hidden="true" />
  </PreferenceMenu>
</template>
