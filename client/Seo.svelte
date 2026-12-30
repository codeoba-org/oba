<!-- Title, description and link previews. Anything left out uses the site's values from app.rb. -->
<script lang="ts">
  import { getSite, getUrl, getLocale } from './index'

  let {
    title,
    description,
    image = '/og.png',
    type = 'website',
    canonical,
  }: {
    title?: string
    description?: string | null
    image?: string | null
    type?: 'website' | 'article'
    /** The address search engines should use. By default this page without its query string. */
    canonical?: string
  } = $props()

  const site = $derived(getSite())
  const absolute = (path: string) => (/^https?:\/\//.test(path) ? path : site.url + path)
  const fullTitle = $derived(title && title !== site.name ? `${title} · ${site.name}` : site.name)
  const text = $derived(description || site.description)
  const address = $derived(absolute(canonical ?? getUrl().split('?')[0]))
  const picture = $derived(absolute(image || '/og.png'))
</script>

<svelte:head>
  <title>{fullTitle}</title>
  <meta name="description" content={text} />
  <link rel="canonical" href={address} />
  <meta property="og:site_name" content={site.name} />
  <meta property="og:title" content={title ?? site.name} />
  <meta property="og:description" content={text} />
  <meta property="og:type" content={type} />
  <meta property="og:url" content={address} />
  <meta property="og:image" content={picture} />
  <meta property="og:locale" content={getLocale()} />
  <meta name="twitter:card" content="summary_large_image" />
</svelte:head>
