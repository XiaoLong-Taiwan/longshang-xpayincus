import { h } from 'vue'
import { useData, withBase } from 'vitepress'
import DefaultTheme from 'vitepress/theme'
import './style.css'

export default {
  extends: DefaultTheme,
  Layout() {
    const { page, lang } = useData()
    return h(DefaultTheme.Layout, null, {
      // Keep direct article-to-article links for the two complete editions.
      'doc-before': () => {
        if (lang.value === 'zh-TW' || page.value.isNotFound) return null
        const english = lang.value === 'en-US'
        const path = page.value.relativePath.replace(/^en\//, '').replace(/\.md$/, '')
        return h('a', {
          href: withBase(`${english ? '' : '/en'}/${path}`),
          hreflang: english ? 'zh-CN' : 'en-US',
          class: 'article-language'
        }, english ? '简体中文' : 'English')
      }
    })
  }
}
