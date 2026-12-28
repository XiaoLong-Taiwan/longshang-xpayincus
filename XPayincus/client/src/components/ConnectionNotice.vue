<script setup lang="ts">
import { onMounted, onBeforeUnmount, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import { interfaceUpdate, reloadInterface } from '@/utils/staleAssetRecovery'

const { t } = useI18n()
const offline = ref(!navigator.onLine)
const restored = ref(false)
const dismissed = ref(false)
let timer: number | undefined
function changed() {
  const wasOffline = offline.value
  offline.value = !navigator.onLine
  restored.value = wasOffline && !offline.value
  dismissed.value = false
  clearTimeout(timer)
  if (restored.value) timer = window.setTimeout(() => { restored.value = false }, 6000)
}
onMounted(() => {
  window.addEventListener('online', changed)
  window.addEventListener('offline', changed)
})
onBeforeUnmount(() => {
  clearTimeout(timer)
  window.removeEventListener('online', changed)
  window.removeEventListener('offline', changed)
})
</script>

<template>
  <aside v-if="!dismissed && (offline || restored || interfaceUpdate)" class="connection-notice card flex flex-wrap items-center gap-3 p-3 text-sm shadow-lg" role="status">
    <span class="min-w-0 flex-[1_1_14rem]">{{ t(offline ? 'workspaceUX.offline' : interfaceUpdate ? 'workspaceUX.update' : 'workspaceUX.online') }}</span>
    <button v-if="interfaceUpdate && !offline" type="button" class="btn-primary" @click="reloadInterface">{{ t('workspaceUX.reload') }}</button>
    <button type="button" class="btn-secondary" @click="dismissed = true">{{ t('common.close') }}</button>
  </aside>
</template>

<style scoped>
.connection-notice {
  position: fixed;
  z-index: 48;
  inset-inline: max(1rem, env(safe-area-inset-left)) max(1rem, env(safe-area-inset-right));
  bottom: max(1rem, env(safe-area-inset-bottom));
  margin: auto;
  max-width: 44rem;
  max-height: 50dvh;
  overflow: auto;
}
</style>
