<!-- Search, and all pages of the docs. -->
<script lang="ts">
  import { Link, router } from '$oba'

  type Group = { title: string; docs: { slug: string; title: string }[] }
  let { groups, slug, q = '' }: { groups: Group[]; slug?: string; q?: string } = $props()

  // Works without JavaScript too: then the browser opens /docs?q=... itself.
  function search(event: SubmitEvent) {
    event.preventDefault()
    const words = new FormData(event.currentTarget as HTMLFormElement).get('q') as string
    router.visit(`/docs?q=${encodeURIComponent(words)}`)
  }
</script>

{#snippet list()}
  {#each groups as group (group.title)}
    <h2>{group.title}</h2>
    <ul>
      {#each group.docs as doc (doc.slug)}
        <li><Link href="/docs/{doc.slug}" aria-current={doc.slug === slug ? 'page' : undefined}>{doc.title}</Link></li>
      {/each}
    </ul>
  {/each}
{/snippet}

<div class="menu">
  <form action="/docs" role="search" onsubmit={search}>
    <input type="search" name="q" value={q} placeholder="Search the docs" aria-label="Search the docs" maxlength="100" />
  </form>
  <nav class="wide" aria-label="Docs">{@render list()}</nav>
  <details class="small">
    <summary>All pages</summary>
    <nav aria-label="Docs">{@render list()}</nav>
  </details>
</div>

<style>
  .menu {
    font-size: 0.95rem;
  }

  input {
    width: 100%;
    padding: 0.55rem 0.8rem;
    border: 1px solid var(--soft);
    border-radius: 7px;
    background: var(--paper);
  }

  input::placeholder {
    color: var(--soft);
    opacity: 1;
  }

  input:focus-visible {
    outline-color: var(--accent);
    outline-offset: 1px;
    border-radius: 7px;
  }

  h2 {
    margin: 1.6rem 0 0.35rem;
    font: 600 0.95rem/1.4 var(--body);
    letter-spacing: 0;
  }

  ul {
    margin: 0;
    padding: 0;
    list-style: none;
  }

  li :global(a) {
    display: block;
    padding: 0.24rem 0;
    color: var(--soft);
    text-decoration: none;
  }

  li :global(a:hover) {
    color: var(--ink);
    text-decoration: underline;
  }

  li :global([aria-current]) {
    color: var(--accent);
    font-weight: 600;
  }

  summary {
    padding: 0.9rem 0 0;
    font-weight: 600;
    cursor: pointer;
  }

  .small {
    display: none;
  }

  @media (max-width: 56rem) {
    .wide {
      display: none;
    }

    .small {
      display: block;
    }
  }
</style>
