<script setup lang="ts">
import { onBeforeUnmount, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import api from '@/api'
import ListPagination from '@/components/ListPagination.vue'
import { useAuthStore } from '@/stores/auth'

const { t } = useI18n()
const auth = useAuthStore()
const model = defineModel<number | null>({ required: true })
defineProps<{ disabled?: boolean }>()
interface Choice {
  id: number
  name: string
  host?: { name?: string }
}
const choices = ref<Choice[]>([])
const selected = ref<Choice>()
const search = ref('')
const page = ref(1)
const pageSize = 10
const total = ref(0)
const loading = ref(false)
const error = ref(false)
const invalid = ref(false)
const open = ref(false)
let sequence = 0
let checking = 0
let timer: ReturnType<typeof setTimeout> | undefined

// An instance visible to a host manager might not belong to them.
async function owned(id: number): Promise<Choice | undefined> {
  const response = await api.instances.get(id) as unknown as { instance: Choice & { user_id?: number; isInstanceOwner?: boolean } }
  const item = response.instance
  if (item?.id !== id || (item.isInstanceOwner !== true && (!auth.user || item.user_id !== auth.user.id))) return
  return { id: item.id, name: item.name }
}

async function verify(): Promise<boolean> {
  const current = ++checking
  const id = model.value
  if (id == null) {
    selected.value = undefined
    invalid.value = false
    return true
  }
  const match = await owned(id).catch(() => undefined)
  if (current !== checking || model.value !== id) return false
  selected.value = match
  invalid.value = !match
  return !!match
}

async function load(next = 1) {
  clearTimeout(timer)
  const request = ++sequence
  const query = search.value.trim()
  loading.value = true
  error.value = false
  try {
    const response = await api.instances.list({ page: next, pageSize, search: query || undefined })
    if (request !== sequence) return
    const rows = (response as typeof response & { instances?: Choice[] }).instances ?? response.items
    const number = Number(query.replace(/^#/, ''))
    const exact = next === 1 && /^#?[1-9]\d*$/.test(query) && Number.isSafeInteger(number) && !rows.some(row => row.id === number)
      ? await owned(number).catch(() => undefined) : undefined
    if (request !== sequence) return
    choices.value = exact ? [exact, ...rows] : rows
    total.value = response.total
    page.value = next
  } catch {
    if (request === sequence) error.value = true
  } finally {
    if (request === sequence) loading.value = false
  }
}

function select(id: number | null) {
  open.value = false
  model.value = id
}
watch(model, () => { void verify() }, { immediate: true })
watch(search, () => {
  sequence++
  clearTimeout(timer)
  loading.value = true
  timer = setTimeout(() => load(1), 300)
})
watch(open, value => {
  if (value) void load(1)
  else {
    sequence++
    clearTimeout(timer)
  }
})
onBeforeUnmount(() => {
  sequence++
  checking++
  clearTimeout(timer)
})
defineExpose({ verify })
</script>

<template>
  <fieldset class="min-w-0 space-y-2 [overflow-wrap:anywhere]" :disabled="disabled">
    <legend class="mb-2 text-sm font-medium">{{ t('tickets.selectInstance') }}</legend>
    <div class="flex flex-wrap items-center gap-2">
      <button type="button" class="btn btn-secondary h-auto max-w-full whitespace-normal text-left"
        :aria-expanded="open" @click="open = !open">
        <template v-if="model != null">#{{ model }} {{ selected?.name }}</template>
        <template v-else>{{ t('tickets.selectInstanceHint') }}</template>
      </button>
      <button v-if="model != null" type="button" class="btn btn-ghost" @click="select(null)">{{ t('serviceUX.unlink') }}</button>
    </div>
    <p v-if="invalid" role="alert" class="text-sm text-rose-600">
      {{ t('serviceUX.instanceUnavailable') }}
      <button type="button" class="underline" @click="verify">{{ t('common.retry') }}</button>
    </p>
    <div v-if="open" class="space-y-2 rounded-xl border border-themed p-3" @keydown.esc.stop="open = false">
      <input v-model="search" class="input w-full" type="search" maxlength="128" :aria-label="t('serviceUX.selectById')"
        :placeholder="t('serviceUX.selectById')" @keydown.enter.prevent="load(1)" />
      <p v-if="loading" role="status" class="text-sm">{{ t('common.loading') }}</p>
      <p v-else-if="error" role="alert" class="text-sm">
        {{ t('serviceUX.instanceFailed') }}
        <button type="button" class="underline" @click="load(page)">{{ t('common.retry') }}</button>
      </p>
      <template v-else>
        <p v-if="!choices.length" class="text-sm">{{ search.trim() ? t('serviceUX.noResult') : t('tickets.noInstancesHint') }}</p>
        <button v-for="item in choices" :key="item.id" type="button" class="block min-h-11 w-full rounded p-2 text-left text-sm hover:bg-themed-secondary"
          :aria-pressed="model === item.id" @click="select(item.id)">
          <strong>#{{ item.id }}</strong> {{ item.name }} <span v-if="item.host?.name" class="text-themed-muted">· {{ item.host.name }}</span>
        </button>
        <ListPagination :page="page" :page-size="pageSize" :total="total" @change="load" />
      </template>
    </div>
  </fieldset>
</template>
