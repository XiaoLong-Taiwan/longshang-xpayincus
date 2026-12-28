<script setup lang="ts">
import { onBeforeUnmount, onDeactivated, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import { useToast } from '@/stores/toast'

const props = defineProps<{
  target: string
  tab: { id: string; status: string; ws: WebSocket | null; terminal: { getSelection(): string; paste(text: string): void } | null }
  statusText: string
  accessory: boolean
}>()
const emit = defineEmits<{ toggle: [] }>()
const { t } = useI18n()
const toast = useToast()
const previewDialog = ref<HTMLDialogElement>()
const preview = ref('')
let pending: (() => void) | undefined
let sequence = 0

function cancel() {
  sequence++
  pending = undefined
  preview.value = ''
  previewDialog.value?.close()
}
watch(() => [props.tab.id, props.tab.ws, props.tab.status, props.target], cancel, { flush: 'sync' })
onBeforeUnmount(cancel)
onDeactivated(cancel)

function confirmSend() {
  const send = pending
  pending = undefined
  send?.()
  cancel()
}

async function paste(provided?: string, command = false) {
  if (pending) return
  const socket = props.tab.ws
  const tabId = props.tab.id
  const request = ++sequence
  const valid = () => request === sequence && props.tab.id === tabId && props.tab.status === 'connected' &&
    socket === props.tab.ws && socket?.readyState === WebSocket.OPEN
  if (!valid()) return
  try {
    const text = provided ?? await navigator.clipboard.readText()
    if (!text || !valid()) return
    const send = () => {
      if (!valid()) return
      // Preserve xterm bracketed paste and newline handling for clipboard text.
      if (command) socket?.send(/[\r\n]$/.test(text) ? text : text + '\r')
      else props.tab.terminal?.paste(text)
    }
    if (/[\r\n]/.test(text)) {
      pending = send
      preview.value = text.replace(/\r\n?|\n/g, '↵\n')
      previewDialog.value?.showModal()
    } else send()
  } catch {
    cancel()
    toast.error(t('instanceUX.clipboardFail'))
  }
}

async function copy() {
  const text = props.tab.terminal?.getSelection()
  if (!text) return
  try {
    await navigator.clipboard.writeText(text)
  } catch {
    const field = document.createElement('textarea')
    field.value = text
    field.style.cssText = 'position:fixed;opacity:0'
    document.body.appendChild(field)
    try {
      field.select()
      if (!document.execCommand('copy')) toast.error(t('instanceUX.clipboardFail'))
    } catch {
      toast.error(t('instanceUX.clipboardFail'))
    } finally {
      field.remove()
    }
  }
}
defineExpose({ copy, paste })
</script>

<template>
  <div class="session-bar flex shrink-0 items-center gap-2 border-b border-neutral-800 bg-neutral-950 px-2 text-sm text-neutral-100">
    <span class="min-w-0 flex-1 truncate font-mono" :title="target">{{ target }}</span>
    <span role="status" class="max-w-[36%] truncate" :title="statusText">{{ statusText }}</span>
    <button type="button" class="min-h-11 min-w-11 rounded-md px-1 hover:bg-neutral-800" :aria-pressed="accessory" @click="emit('toggle')">
      {{ t('instanceUX.keyboard') }}
    </button>
    <slot />
    <dialog ref="previewDialog" class="m-auto max-h-[90dvh] w-[min(94vw,36rem)] overflow-auto rounded-xl border border-themed bg-themed-surface p-4 text-themed backdrop:bg-black/60"
      :aria-label="t('instanceUX.pasteTitle')" @cancel.prevent="cancel" @keydown.stop @paste.stop.prevent>
      <h2 class="font-semibold">{{ t('instanceUX.pasteTitle') }}</h2>
      <p class="my-2 break-all font-mono">{{ target }}</p>
      <p>{{ t('instanceUX.pasteHint') }}</p>
      <pre class="my-3 max-h-[38dvh] overflow-auto whitespace-pre-wrap break-all rounded-md bg-themed-secondary p-3" dir="ltr">{{ preview }}</pre>
      <div class="flex flex-wrap justify-end gap-2">
        <button type="button" autofocus class="btn btn-secondary" @click="cancel">{{ t('common.cancel') }}</button>
        <button type="button" class="btn btn-primary" @click="confirmSend">{{ t('instanceUX.send') }}</button>
      </div>
    </dialog>
  </div>
</template>
