<script setup lang="ts">
import { computed } from 'vue'
import { useI18n } from 'vue-i18n'

const props = defineProps<{ page: number; total: number; pageSize: number; disabled?: boolean }>()
const emit = defineEmits<{ change: [page: number] }>()
const { t } = useI18n()
const pages = computed(() => Math.max(1, Math.ceil(props.total / props.pageSize)))
</script>

<template>
  <nav v-if="total > 0 || page > 1" class="flex flex-col gap-2 py-3 sm:flex-row sm:items-center sm:justify-between" :aria-label="t('listControls.pagination')">
    <span class="text-center text-sm tabular-nums text-themed-secondary" role="status">{{ t('listControls.total', { count: total }) }}</span>
    <div class="grid grid-cols-[1fr_auto_1fr] items-center gap-2 sm:flex">
      <button type="button" class="btn btn-secondary justify-center" :disabled="disabled || page <= 1" @click="emit('change', page - 1)">{{ t('operations.previous') }}</button>
      <span class="text-sm tabular-nums" aria-current="page">{{ page }} / {{ pages }}</span>
      <button type="button" class="btn btn-secondary justify-center" :disabled="disabled || page >= pages" @click="emit('change', page + 1)">{{ t('operations.next') }}</button>
    </div>
  </nav>
</template>
