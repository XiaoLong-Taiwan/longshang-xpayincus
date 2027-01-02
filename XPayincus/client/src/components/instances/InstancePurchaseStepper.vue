<script setup lang="ts">
import { computed } from 'vue'
import { useI18n } from 'vue-i18n'

const { t } = useI18n()

interface Step {
  id: number
  label: string
}

const props = withDefaults(defineProps<{
  activeStep: number
  steps?: Step[]
  blocker?: string
  paid?: boolean
  canContinue?: boolean
  canSubmit?: boolean
  submitting?: boolean
  status?: 'idle' | 'creating' | 'success' | 'failure'
}>(), {
  blocker: '',
  paid: false,
  canContinue: true,
  canSubmit: false,
  submitting: false,
  status: 'idle'
})

const emit = defineEmits<{
  'update:activeStep': [step: number]
  next: []
  previous: []
  submit: []
}>()

const steps = computed<Step[]>(() => props.steps || [
  { id: 1, label: t('instanceUX.packageStep') },
  { id: 2, label: t('instanceUX.configStep') },
  { id: 3, label: t('instanceUX.confirmStep') },
  { id: 4, label: props.paid ? t('instanceUX.paymentStep') : t('instanceUX.confirmStep') }
])
const isCreating = computed(() => props.status === 'creating' || props.submitting)
const isComplete = computed(() => props.status === 'success')
const isFailed = computed(() => props.status === 'failure')

function goToStep(step: Step): void {
  if (isCreating.value || step.id > props.activeStep) return
  emit('update:activeStep', step.id)
}
</script>

<template>
  <div class="purchase-stepper" data-instance-purchase-stepper>
    <div v-if="isCreating" class="mb-4 rounded-lg border border-themed bg-themed-tertiary p-4 text-sm text-themed-secondary" data-state="creating">
      <div class="flex items-center gap-2">
        <span class="h-4 w-4 animate-spin rounded-full border-2 border-themed border-t-transparent" />
        <span>{{ t('instance.createPage.creating') }} {{ t('instanceUX.sending') }}</span>
      </div>
    </div>
    <div v-else-if="isComplete" class="mb-4 rounded-lg border border-green-500/30 bg-green-500/10 p-4 text-sm text-green-700 dark:text-green-300" data-state="success">
      {{ t('instance.createPage.createSuccess') }}
    </div>
    <div v-else-if="isFailed" class="mb-4 rounded-lg border border-rose-500/30 bg-rose-500/10 p-4 text-sm text-rose-700 dark:text-rose-300" data-state="failure">
      {{ t('instanceUX.submitFailed') }}
    </div>

    <slot />

    <div v-if="!isCreating && !isComplete" class="purchase-stepper-footer border-t border-themed px-2 py-1 sm:px-4 sm:pb-3 sm:pt-4">
      <nav :aria-label="t('instance.createPage.flowLabel')" class="grid grid-cols-4 gap-1 pb-1 sm:gap-2 sm:pb-3">
        <button
          v-for="step in steps"
          :key="step.id"
          type="button"
          class="flex min-h-11 min-w-11 items-center justify-center gap-1 border-b-2 px-1 py-1 text-center text-xs transition-colors sm:justify-start sm:px-2 sm:py-2 sm:text-left sm:text-sm"
          :class="step.id === props.activeStep ? 'border-themed font-semibold text-themed' : step.id < props.activeStep ? 'border-themed text-themed-secondary' : 'border-transparent text-themed-muted'"
          :disabled="isCreating || step.id > props.activeStep"
          :aria-current="step.id === props.activeStep ? 'step' : undefined"
          :aria-label="`${step.label}${step.id < props.activeStep ? t('instanceUX.completed') : step.id === props.activeStep ? t('instanceUX.current') : t('instanceUX.incomplete')}`"
          @click="goToStep(step)"
        >
          <span class="inline-flex h-5 w-5 shrink-0 items-center justify-center rounded-full border border-themed font-mono text-[10px]">{{ step.id < props.activeStep ? '✓' : step.id }}</span>{{ step.label }}
        </button>
      </nav>
      <p id="purchase-blocker" role="status" class="mb-1 text-sm text-themed-secondary">{{ blocker }}</p>
      <div class="purchase-stepper-actions flex justify-between gap-2">
        <button v-if="props.activeStep > 1" type="button" class="btn btn-secondary" :disabled="isCreating" @click="emit('previous')">{{ t('common.previous') }}</button>
        <button v-if="props.activeStep < steps.length" type="button" aria-describedby="purchase-blocker" class="btn-primary" :disabled="!props.canContinue || isCreating" @click="emit('next')">{{ t('common.next') }}</button>
        <button v-else type="button" aria-describedby="purchase-blocker" class="btn-primary" data-action="submit" :disabled="!props.canSubmit || isCreating" @click="$event.detail < 2 && emit('submit')">
          {{ props.paid ? t('instanceUX.paymentSubmit') : t('instance.createPage.title') }}
        </button>
      </div>
    </div>
  </div>
</template>

<style scoped>
.purchase-stepper {
  width: 100%;
  min-width: 0;
  box-sizing: border-box;
}

.purchase-stepper-footer {
  background: var(--kawaii-surface);
  width: 100%;
  box-sizing: border-box;
}

.purchase-stepper-footer button.btn-primary {
  margin-left: auto;
}

@media (max-width: 639px) {
  .purchase-stepper-actions > button {
    min-height: 2.75rem;
    min-width: 2.75rem;
    justify-content: center;
  }
}

@media (max-height: 520px) {
  .purchase-stepper-footer { padding-block: 0.125rem; }
  .purchase-stepper-footer > nav { display: none; }
  #purchase-blocker { max-height: 3rem; overflow: auto; }
}
</style>
