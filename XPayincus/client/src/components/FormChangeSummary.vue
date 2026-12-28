<script setup lang="ts">
import { useI18n } from 'vue-i18n'
import type { FieldChange } from '@/composables/useFormChanges'

defineProps<{ changes: FieldChange[] }>()
const { t } = useI18n()
function display(value: FieldChange['before']) {
  if (typeof value === 'boolean') return t(value ? 'common.yes' : 'common.no')
  return value == null || value === '' ? '—' : String(value)
}
</script>

<template>
  <section v-if="changes.length" class="space-y-3 rounded-xl border border-themed p-4 text-sm text-themed [overflow-wrap:anywhere]">
    <h3 class="font-semibold">{{ t('opsUX.changes', { count: changes.length }) }}</h3>
    <p class="text-themed-muted"><slot /></p>
    <dl class="divide-y divide-themed">
      <div v-for="item in changes" :key="item.key" class="grid gap-1 py-2 sm:grid-cols-3 sm:gap-3">
        <dt class="font-medium">{{ item.label }}</dt>
        <dd v-if="item.hidden" class="text-themed-muted sm:col-span-2">{{ t('opsUX.hiddenValue') }}</dd>
        <template v-else>
          <dd class="text-themed-muted"><span class="mr-2 text-xs">{{ t('opsUX.before') }}</span>{{ display(item.before) }}</dd>
          <dd><span class="mr-2 text-xs text-themed-muted">{{ t('opsUX.after') }}</span>{{ display(item.after) }}</dd>
        </template>
      </div>
    </dl>
  </section>
</template>
