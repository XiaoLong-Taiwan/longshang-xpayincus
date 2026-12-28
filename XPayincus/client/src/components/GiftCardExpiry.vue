<script setup lang="ts">
import { useI18n } from 'vue-i18n'
import { formatDate } from '@/utils/formatters'

defineProps<{ value?: string | null }>()
const { t, locale } = useI18n()
const zone = Intl.DateTimeFormat().resolvedOptions().timeZone
</script>

<template>
  <span v-if="!value">{{ t('giftCards.neverExpires') }}</span>
  <details v-else-if="Number.isFinite(Date.parse(value))" class="[overflow-wrap:anywhere]">
    <summary class="cursor-pointer">{{ formatDate(value, locale) }}</summary>
    <span class="block">{{ zone }}</span>
    <time :datetime="value" class="tabular-nums">{{ new Date(value).toISOString().replace('T', ' ').replace('.000Z', ' UTC') }}</time>
  </details>
  <span v-else>—</span>
</template>
