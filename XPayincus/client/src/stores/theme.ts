import { defineStore } from 'pinia'
import { computed, ref, watch } from 'vue'
import { useEventListener, usePreferredDark } from '@vueuse/core'

type ThemeMode = 'light' | 'dark' | 'system'

function savedMode(): ThemeMode {
  try {
    const saved = localStorage.getItem('theme')
    if (saved === 'light' || saved === 'dark') return saved
  } catch {
    // A blocked preference store should still allow a theme for this tab.
  }
  return 'system'
}

export const useThemeStore = defineStore('theme', () => {
  const mode = ref<ThemeMode>(savedMode())
  const systemDark = usePreferredDark()
  const resolvedTheme = computed(() =>
    mode.value === 'system' ? (systemDark.value ? 'dark' : 'light') : mode.value
  )
  const isDark = computed(() => resolvedTheme.value === 'dark')

  function applyTheme() {
    const { classList } = document.documentElement
    classList.toggle('dark', isDark.value)
    classList.toggle('light', !isDark.value)
    document.querySelector('meta[name="theme-color"]')
      ?.setAttribute('content', isDark.value ? '#111111' : '#f5f5f5')
  }

  function setTheme(newMode: ThemeMode) {
    mode.value = newMode
    try {
      localStorage.setItem('theme', newMode)
    } catch {
      // The in-memory selection is still valid.
    }
  }

  function toggleTheme() {
    const modes: ThemeMode[] = ['dark', 'light', 'system']
    setTheme(modes[(modes.indexOf(mode.value) + 1) % modes.length])
  }

  watch(resolvedTheme, applyTheme, { flush: 'sync' })
  useEventListener('storage', event => {
    if (event.key === 'theme' || event.key === null) mode.value = savedMode()
  })

  return { mode, resolvedTheme, isDark, toggleTheme, setTheme, applyTheme, init: applyTheme }
})
