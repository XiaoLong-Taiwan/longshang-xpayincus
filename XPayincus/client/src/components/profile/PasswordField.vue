<script setup lang="ts">
import { ref } from 'vue'
import { Eye, EyeOff } from 'lucide-vue-next'

defineOptions({ inheritAttrs: false })
defineProps<{ id: string }>()
const password = defineModel<string>({ required: true })
const visible = ref(false)
</script>

<template>
  <div class="password-field">
    <input :id="id" v-bind="$attrs" v-model="password" :type="visible ? 'text' : 'password'" class="input" />
    <button
      type="button"
      class="rounded-md text-themed-muted hover:bg-themed-hover hover:text-themed"
      :aria-label="$t(visible ? 'auth.hidePassword' : 'auth.showPassword')"
      :aria-controls="id"
      @click="visible = !visible"
    >
      <component :is="visible ? EyeOff : Eye" :size="16" aria-hidden="true" />
    </button>
  </div>
</template>

<style scoped>
.password-field {
  position: relative;
  min-width: 0;
}

.password-field input.input {
  width: 100%;
  padding-inline-end: 56px;
}

.password-field button {
  position: absolute;
  inset-inline-end: 6px;
  top: 50%;
  transform: translateY(-50%);
  display: grid;
  place-items: center;
  width: 44px;
  height: min(44px, 100%);
}
</style>
