<script lang="ts">
  import { Link, Seo, router } from '$oba'
  import type { PageProps } from '$oba/types'
  import Menu from '../Menu.svelte'

  let { title, description, html, slug, sections, groups }: PageProps<'docs/_page'> = $props()

  const docs = $derived(groups.flatMap((group) => group.docs))
  const here = $derived(docs.findIndex((doc) => doc.slug === slug))
  const before = $derived(docs[here - 1])
  const next = $derived(docs[here + 1])

  // The text is HTML from Ruby, so its links and buttons are handled here.
  function click(event: MouseEvent) {
    const target = event.target as HTMLElement
    const button = target.closest<HTMLButtonElement>('[data-copy]')
    if (button) return copy(button)
    const href = target.closest('a')?.getAttribute('href')
    if (!href?.startsWith('/docs/') || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey || event.button !== 0) return
    event.preventDefault()
    router.visit(href)
  }

  async function copy(button: HTMLButtonElement) {
    const code = button.closest('figure')?.querySelector('code')?.textContent ?? ''
    try {
      await navigator.clipboard.writeText(code)
      button.textContent = 'Copied'
    } catch {
      button.textContent = 'Not allowed'
    }
    setTimeout(() => (button.textContent = 'Copy'), 1500)
  }
</script>

<Seo {title} {description} type="article" />

<Menu {groups} {slug} />

<article>
  <h1>{title}</h1>
  <!-- svelte-ignore a11y_click_events_have_key_events, a11y_no_static_element_interactions : it only listens for its links and buttons, which have keys -->
  <div class="prose" onclick={click}>{@html html}</div>

  <nav class="around" aria-label="Previous and next page">
    {#if before}<Link href="/docs/{before.slug}"><span>Before this</span>{before.title}</Link>{/if}
    {#if next}<Link href="/docs/{next.slug}" class="next"><span>Read next</span>{next.title}</Link>{/if}
  </nav>
</article>

<aside>
  {#if sections.length > 1}
    <nav aria-label="On this page">
      <h2>On this page</h2>
      <ul>
        {#each sections as section (section.id)}<li><a href="#{section.id}">{section.title}</a></li>{/each}
      </ul>
    </nav>
  {/if}
  <p><a href="/docs/{slug}/markdown">This page as Markdown</a></p>
</aside>

<style>
  h1 {
    font-size: clamp(1.8rem, 3.4vw, 2.7rem);
  }

  .prose {
    margin-top: 1.5rem;
    font-size: 1.0625rem;
    line-height: 1.7;
  }

  .prose :global {
    > * {
      margin: 0 0 1.15rem;
    }

    h2 {
      margin: 3.2rem 0 0.9rem;
      font-size: 1.45rem;
    }

    h3 {
      margin: 2.4rem 0 0.7rem;
      font-size: 1.1rem;
    }

    a {
      color: var(--accent);
    }

    ul,
    ol {
      padding-left: 1.4rem;
    }

    li {
      margin: 0.4rem 0;
      padding-left: 0.2rem;
    }

    li::marker {
      color: var(--accent);
    }

    li > figure,
    li > p {
      margin: 0.7rem 0;
    }

    :not(pre) > code {
      padding: 0.12em 0.36em;
      border-radius: 4px;
      background: var(--panel);
      font-size: 0.875em;
      overflow-wrap: anywhere;
    }

    figure.code {
      position: relative;
      border-radius: 9px;
      background: var(--walnut);
      overflow: hidden;
    }

    figcaption {
      display: flex;
      justify-content: space-between;
      color: #cdbfc2;
      font: 0.8125rem/1.5 var(--mono);
    }

    figure.named figcaption {
      padding: 0.55rem 5rem 0.55rem 1.2rem;
      background: var(--walnut-2);
      overflow-wrap: anywhere;
    }

    [data-copy] {
      position: absolute;
      top: 0.4rem;
      right: 0.5rem;
      padding: 0.2rem 0.6rem;
      border: 0;
      border-radius: 5px;
      background: var(--walnut-2);
      color: #e6dadc;
      font: 500 0.8125rem/1.5 var(--body);
      opacity: 0;
      transition: opacity 0.15s;
    }

    figure:hover [data-copy],
    [data-copy]:focus-visible {
      opacity: 1;
    }

    [data-copy]:hover {
      background: #46343a;
    }

    @media (hover: none) {
      [data-copy] {
        opacity: 1;
      }
    }

    pre {
      padding: 1rem 1.2rem 1.1rem;
    }

    pre:focus-visible {
      outline: 2px solid var(--weld);
      outline-offset: -3px;
    }

    .table {
      overflow-x: auto;
    }

    table {
      width: 100%;
      border-collapse: collapse;
      font-size: 0.97rem;
      line-height: 1.55;
    }

    th {
      font-weight: 600;
    }

    th,
    td {
      padding: 0.6rem 1.25rem 0.6rem 0;
      border-bottom: 1px solid var(--line);
      text-align: left;
      vertical-align: top;
    }

    td:first-child {
      min-width: 9rem;
    }

    td:first-child code {
      white-space: nowrap;
    }
  }

  .around {
    display: flex;
    justify-content: space-between;
    gap: 1.5rem;
    margin-top: 4rem;
    padding-top: 1.5rem;
    border-top: 1px solid var(--line);
  }

  .around :global(a) {
    color: var(--accent);
    font-size: 1.1rem;
    font-weight: 600;
    text-decoration: none;
  }

  .around :global(a:hover) {
    text-decoration: underline;
  }

  .around :global(.next) {
    margin-left: auto;
    text-align: right;
  }

  .around span {
    display: block;
    color: var(--soft);
    font-size: 0.9rem;
    font-weight: 400;
  }

  aside {
    font-size: 0.9rem;
  }

  aside nav {
    position: sticky;
    top: 1.5rem;
  }

  aside h2 {
    margin-bottom: 0.4rem;
    font: 600 0.9rem/1.4 var(--body);
    letter-spacing: 0;
  }

  aside ul {
    margin: 0;
    padding: 0;
    list-style: none;
  }

  aside a {
    display: block;
    padding: 0.22rem 0;
    color: var(--soft);
    text-decoration: none;
  }

  aside a:hover {
    color: var(--ink);
    text-decoration: underline;
  }

  aside p {
    margin-top: 1.2rem;
  }

  @media (max-width: 75rem) {
    aside {
      grid-column: 2;
    }

    aside nav {
      display: none;
    }
  }

  @media (max-width: 56rem) {
    aside {
      grid-column: 1;
    }
  }
</style>
