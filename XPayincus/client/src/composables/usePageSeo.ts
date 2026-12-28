import { toValue, watchEffect, type MaybeRefOrGetter } from 'vue'
import { useRoute } from 'vue-router'
import { useConfigStore } from '@/stores/config'

interface SeoOptions {
  title: string
  description: string
  canonical?: string
  keywords?: string
  robots?: string
  ogType?: string
  image?: string
}

function toAbsoluteUrl(url: string): string {
  if (typeof window === 'undefined') {
    return url
  }
  return new URL(url, window.location.origin).href
}

function upsertMetaByName(name: string, content: string): void {
  let element = document.querySelector(`meta[name="${name}"]`) as HTMLMetaElement | null
  if (!element) {
    element = document.createElement('meta')
    element.setAttribute('name', name)
    document.head.appendChild(element)
  }

  element.content = content
}

function upsertMetaByProperty(property: string, content: string): void {
  let element = document.querySelector(`meta[property="${property}"]`) as HTMLMetaElement | null
  if (!element) {
    element = document.createElement('meta')
    element.setAttribute('property', property)
    document.head.appendChild(element)
  }

  element.content = content
}

function upsertCanonical(href: string): void {
  let element = document.querySelector('link[rel="canonical"]') as HTMLLinkElement | null
  if (!element) {
    element = document.createElement('link')
    element.setAttribute('rel', 'canonical')
    document.head.appendChild(element)
  }

  element.href = href
}

export function applyPublicSeo(options: SeoOptions): void {
  const configStore = useConfigStore()
  const brandName = configStore.brandName?.trim() || 'Incudal'
  const image = toAbsoluteUrl(options.image || configStore.brandLogoUrl?.trim() || '/incudal_logo.webp')
  const canonical = options.canonical || toAbsoluteUrl(window.location.pathname)
  const robots = options.robots || 'index,follow'

  document.title = options.title
  upsertMetaByName('description', options.description)
  upsertMetaByName('keywords', options.keywords || '')
  upsertMetaByName('robots', robots)

  upsertMetaByProperty('og:site_name', brandName)
  upsertMetaByProperty('og:type', options.ogType || 'website')
  upsertMetaByProperty('og:title', options.title)
  upsertMetaByProperty('og:description', options.description)
  upsertMetaByProperty('og:url', canonical)
  upsertMetaByProperty('og:image', image)

  upsertMetaByName('twitter:card', 'summary_large_image')
  upsertMetaByName('twitter:title', options.title)
  upsertMetaByName('twitter:description', options.description)
  upsertMetaByName('twitter:image', image)

  upsertCanonical(canonical)
}

export function applyPrivateSeo(title: string): void {
  document.title = title
  upsertMetaByName('robots', 'noindex,nofollow')
  document.head.querySelectorAll(
    'meta[property^="og:"], meta[name^="twitter:"], meta[name="description"], meta[name="keywords"], link[rel="canonical"]'
  ).forEach(element => element.remove())
}

export function usePageSeo(options: MaybeRefOrGetter<SeoOptions>): void {
  const route = useRoute()
  const page = route.name
  watchEffect(() => {
    if (typeof window !== 'undefined' && page === route.name) applyPublicSeo(toValue(options))
  })
}
