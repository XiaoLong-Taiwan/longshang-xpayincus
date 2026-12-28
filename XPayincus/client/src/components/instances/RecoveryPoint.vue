<script setup lang="ts">
import { useI18n } from 'vue-i18n'
import { formatBytes, formatDate } from '@/utils/formatters'
import type { Backup, Snapshot } from '@/types/api'

defineProps<{
  source: Backup | Snapshot
  instanceId: number
  instanceName: string
  policy: string
  status: string
}>()
const { t, locale } = useI18n()
</script>

<template>
  <dl class="grid min-w-0 gap-1 text-sm text-themed-secondary [overflow-wrap:anywhere]">
    <div><dt class="inline">{{ t('instanceUX.source') }} · </dt><dd class="inline font-medium text-themed">{{ source.name }} #{{ source.id }}</dd></div>
    <div><dt class="inline">{{ t('instanceUX.target') }} · </dt><dd class="inline">{{ instanceName }} #{{ instanceId }}</dd></div>
    <div><dt class="inline">{{ t('instanceUX.capacity') }} · </dt><dd class="inline">{{ source.size == null ? '—' : formatBytes(Number(source.size)) }}</dd></div>
    <div><dt class="inline">{{ t('instanceUX.retention') }} · </dt><dd class="inline">{{ policy }} · {{ 'expires_at' in source && source.expires_at ? formatDate(source.expires_at, locale) : t('instanceUX.noExpiry') }}</dd></div>
    <div><dt class="inline">{{ t('instance.statusLabel') }} · </dt><dd class="inline">{{ status }}</dd></div>
    <time :datetime="source.created_at" class="font-mono">{{ formatDate(source.created_at, locale) }}</time>
  </dl>
</template>
