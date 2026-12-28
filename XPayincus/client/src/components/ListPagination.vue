<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'

const props = defineProps<{ page: number; total: number; pageSize: number; disabled?: boolean; sizes?: number[] }>()
const emit = defineEmits<{ change: [page: number]; resize: [size: number] }>()
const { t } = useI18n()
const pages = computed(() => Math.max(1, Math.ceil(props.total / props.pageSize)))
const input = ref(String(props.page))
watch(() => props.page, current => { input.value = String(current) })
function jump() {
  const n = Number(input.value)
  const page = Number.isSafeInteger(n) ? Math.min(pages.value, Math.max(1, n)) : props.page
  input.value = String(page)
  if (!props.disabled && page !== props.page) emit('change', page)
}
</script>

<template>
  <nav v-if="total > 0 || page > 1" class="flex flex-wrap gap-2 py-3 items-center justify-between" :aria-label="t('listControls.pagination')">
    <span class="text-center text-sm tabular-nums text-themed-secondary" role="status">{{ t('listControls.total', { count: total }) }}</span>
    <select v-if="sizes?.length" :value="pageSize" class="input !w-auto" :disabled="disabled" :aria-label="t('consoleUX.perPage')"
      @change="emit('resize', Number(($event.target as HTMLSelectElement).value))">
      <option v-for="size in sizes" :key="size" :value="size">{{ t('consoleUX.perPage') }} · {{ size }}</option>
    </select>
    <div class="grid grid-cols-[1fr_auto_1fr] items-center gap-2 sm:flex">
      <button type="button" class="btn btn-secondary justify-center" :disabled="disabled || page <= 1" @click="emit('change', page - 1)">{{ t('operations.previous') }}</button>
      <span class="text-sm tabular-nums" aria-current="page">{{ page }} / {{ pages }}</span>
      <button type="button" class="btn btn-secondary justify-center" :disabled="disabled || page >= pages" @click="emit('change', page + 1)">{{ t('operations.next') }}</button>
    </div>
    <div v-if="pages > 2" class="flex items-center gap-2">
      <button type="button" class="btn-secondary btn-sm" :aria-label="t('consoleUX.first')" :disabled="disabled || page <= 1" @click="emit('change', 1)">«</button>
      <input v-model="input" inputmode="numeric" type="text" class="input !w-20 text-center tabular-nums" :disabled="disabled"
        :aria-label="t('consoleUX.go')" @keydown.enter.prevent="jump" @change="jump" />
      <button type="button" class="btn-secondary btn-sm" :aria-label="t('consoleUX.last')" :disabled="disabled || page >= pages" @click="emit('change', pages)">»</button>
    </div>
  </nav>
</template>
