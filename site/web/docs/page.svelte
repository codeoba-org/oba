<script lang="ts">
  import { Link, Seo } from '$oba'
  import type { PageProps } from '$oba/types'
  import Menu from './Menu.svelte'

  let { q, groups, results }: PageProps<'docs'> = $props()

  const about: Record<string, string> = {
    Start: 'What oba is, and a first app that you build in an evening.',
    Build: 'What you use every day: pages, forms, data and login.',
    Add: 'For when the app grows: an API, payments, AI and more.',
    Run: 'Tests, errors, settings and going online.',
    More: 'Skills for AI agents, and why oba is built this way.',
  }
</script>

<Seo title={q ? `Search: ${q}` : 'Docs'} description="How to build, test and run an app with oba, the full stack framework for Ruby and Svelte." />

<Menu {groups} {q} />

<div>
  {#if q}
    <h1>{results.length ? `Found for “${q}”` : `Nothing found for “${q}”`}</h1>
    {#if results.length}
      <ol>
        {#each results as result (result.url)}
          <li>
            <Link href={result.url}>{result.title}</Link>
            {#if result.page !== result.title}<span>in {result.page}</span>{/if}
            <p>{result.text}</p>
          </li>
        {/each}
      </ol>
    {:else}
      <p class="lead">Try fewer or other words, or choose a page from the list. All words must be in the same section.</p>
    {/if}
  {:else}
    <h1>Docs</h1>
    <p class="lead">New here? Read <Link href="/docs/overview">how oba works</Link>, and then build <Link href="/docs/start">your first app</Link>.</p>
    {#each groups as group (group.title)}
      <section>
        <h2>{group.title}</h2>
        <p>{about[group.title]}</p>
        <ul>
          {#each group.docs as doc (doc.slug)}<li><Link href="/docs/{doc.slug}">{doc.title}</Link></li>{/each}
        </ul>
      </section>
    {/each}
  {/if}
</div>

<style>
  h1 {
    font-size: clamp(1.7rem, 3vw, 2.4rem);
    overflow-wrap: anywhere;
  }

  .lead {
    margin-top: 1rem;
    font-size: 1.125rem;
  }

  section {
    margin-top: 2.5rem;
  }

  h2 {
    font-size: 1.2rem;
  }

  section p {
    margin-top: 0.35rem;
    color: var(--soft);
  }

  ul {
    margin: 0.8rem 0 0;
    padding: 0;
    columns: 2;
    list-style: none;
  }

  ul li {
    padding: 0.2rem 0;
  }

  ul :global(a),
  ol :global(a) {
    color: var(--accent);
    font-weight: 500;
  }

  ol {
    margin: 1.5rem 0 0;
    padding: 0;
    list-style: none;
  }

  ol li {
    padding: 1rem 0;
    border-top: 1px solid var(--line);
  }

  ol :global(a) {
    font-size: 1.1rem;
    font-weight: 600;
  }

  ol span,
  ol p {
    color: var(--soft);
  }

  ol p {
    margin-top: 0.2rem;
    overflow-wrap: anywhere;
  }

  @media (max-width: 36rem) {
    ul {
      columns: 1;
    }
  }
</style>
