<script setup lang="ts">
import type { Component } from 'vue'

defineProps<{
  icon: Component
  tone: 'blue' | 'emerald' | 'amber' | 'rose'
  label: string
  value: string | number
}>()
</script>

<template>
  <article class="nimbus-metric" :data-tone="tone">
    <div class="flex items-center gap-2">
      <span class="stat-icon" aria-hidden="true"><component :is="icon" :size="14" /></span>
      <div class="min-w-0 flex-1 text-xs font-medium text-themed-muted">
        <slot name="label">{{ label }}</slot>
      </div>
      <slot name="action" />
    </div>
    <slot name="value">
      <p class="nimbus-metric-value font-mono text-xl font-semibold tracking-tight tabular-nums sm:text-2xl">{{ value }}</p>
    </slot>
    <div v-if="$slots.default" class="space-y-1 text-xs leading-relaxed text-themed-muted">
      <slot />
    </div>
  </article>
</template>

<style scoped>
.nimbus-metric {
  --stat-color: var(--chart-1);
  display: flex;
  flex-direction: column;
  gap: 0.5rem;
  min-width: 0;
  padding: 1rem;
  border: 1px solid color-mix(in srgb, var(--border) 70%, transparent);
  border-radius: var(--radius);
  background: var(--card);
  box-shadow: var(--surface-shadow);
  overflow-wrap: anywhere;
}
.nimbus-metric[data-tone="emerald"] { --stat-color: var(--chart-2); }
.nimbus-metric[data-tone="amber"] { --stat-color: var(--chart-3); }
.nimbus-metric[data-tone="rose"] { --stat-color: var(--chart-5); }
.stat-icon {
  display: inline-flex;
  flex: none;
  align-items: center;
  justify-content: center;
  width: 1.75rem;
  height: 1.75rem;
  border-radius: var(--radius);
  color: var(--stat-color);
  background: color-mix(in srgb, var(--stat-color) 10%, transparent);
}
@media (max-width: 639px) {
  .nimbus-metric {
    gap: 0.25rem;
    padding: 0.75rem;
  }
  .stat-icon {
    width: 1.25rem;
    height: 1.25rem;
  }
}
</style>
