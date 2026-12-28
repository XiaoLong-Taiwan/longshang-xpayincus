<script setup lang="ts">
import { watch, onBeforeUnmount } from 'vue'
import { useRoute } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { useAuthStore } from '@/stores/auth'
import { confirmation, finishConfirmation } from '@/composables/useActionConfirmation'

const route = useRoute()
const auth = useAuthStore()
const { t } = useI18n()
function cancel() { finishConfirmation(false) }
watch([() => route.fullPath, () => auth.user?.id, () => auth.isAuthenticated], cancel, { flush: 'sync' })
onBeforeUnmount(cancel)
</script>

<template>
  <Teleport to="body">
    <div v-if="confirmation" class="modal-overlay !z-[200]">
      <div class="modal-backdrop" @click="cancel"></div>
      <section v-dialog-focus class="modal-content space-y-4 p-5" role="alertdialog" aria-labelledby="action-confirm-title"
        aria-describedby="action-confirm-description" @keydown.esc.stop.prevent="cancel">
        <h2 id="action-confirm-title" class="font-semibold">{{ t('workspaceUX.confirm') }}</h2>
        <div id="action-confirm-description" class="space-y-2 text-sm">
          <p class="whitespace-pre-wrap">{{ confirmation.description }}</p>
          <p class="text-themed-muted">{{ t('workspaceUX.danger') }}</p>
        </div>
        <div class="flex flex-wrap justify-end gap-2">
          <button autofocus type="button" class="btn-secondary" @click="cancel">{{ t('common.cancel') }}</button>
          <button type="button" class="btn-danger" @click="finishConfirmation(true)">{{ t('common.confirm') }}</button>
        </div>
      </section>
    </div>
  </Teleport>
</template>
