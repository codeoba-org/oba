<script lang="ts">
  import type { Snippet } from 'svelte'
  import { Link, getUrl } from '$oba'
  import GitHub from './GitHub.svelte'
  import Logo from './Logo.svelte'

  let { children }: { children: Snippet } = $props()

  const path = $derived(getUrl().split(/[?#]/)[0])
  const home = $derived(path === '/')
  const current = (page: string) => (path === page ? 'page' : undefined)
</script>

<a class="skip" href="#main">Skip to the content</a>

<header class:home>
  <Link href="/" class="logo"><Logo /></Link>
  <nav aria-label="Main">
    <Link href="/docs/start" aria-current={current('/docs/start')}>First app</Link>
    <Link href="/docs" aria-current={path.startsWith('/docs') && path !== '/docs/start' && path !== '/docs/agents' ? 'page' : undefined}>Docs</Link>
    <Link href="/docs/agents" aria-current={current('/docs/agents')}>AI agents</Link>
    <GitHub />
  </nav>
</header>

<main id="main" tabindex="-1">{@render children()}</main>

<footer>
  <div class="inner">
    <div class="mark"><Logo /></div>
    <p>An <i lang="tr">oba</i> is a camp of nomads: a few felt tents that belong together, quickly put up, with everything you need inside.</p>
    <ul>
      <li><Link href="/docs">Docs</Link></li>
      <li><Link href="/docs/architecture">Architecture</Link></li>
      <li><a href="/llms.txt">llms.txt</a></li>
      <li><a href="https://codeoba.org">Made by Codeoba</a></li>
    </ul>
  </div>
</footer>

<style>
  .skip {
    position: absolute;
    z-index: 2;
    left: var(--gutter);
    top: -4rem;
    padding: 0.6rem 1rem;
    background: var(--weld);
    color: var(--walnut);
  }

  .skip:focus {
    top: 0.75rem;
  }

  header {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 1rem 2rem;
    padding: 1.1rem var(--gutter);
    color: var(--accent);
    border-bottom: 1px solid var(--line);
  }

  header.home {
    background: var(--madder);
    color: var(--wool);
    border: 0;
  }

  header :global(.logo) {
    height: 2.1rem;
    flex: none;
  }

  nav {
    display: flex;
    gap: clamp(1rem, 3vw, 2.25rem);
    color: var(--ink);
    font-weight: 500;
  }

  .home nav {
    color: inherit;
  }

  nav :global(a) {
    padding: 0.4rem 0;
    text-decoration: none;
    white-space: nowrap;
  }

  nav :global(a:hover),
  nav :global([aria-current]) {
    text-decoration: underline;
    text-decoration-thickness: 2px;
    text-underline-offset: 0.4em;
  }

  main:focus {
    outline: none;
  }

  footer {
    background: var(--madder) url('/hills.svg') center bottom / max(100%, 70rem) auto no-repeat;
    color: var(--wool);
  }

  .inner {
    display: grid;
    grid-template-columns: auto minmax(0, 34rem) auto;
    gap: 2rem clamp(2rem, 6vw, 5rem);
    align-items: start;
    padding: 4rem var(--gutter) clamp(9rem, 18vw, 16rem);
  }

  .mark {
    height: 3rem;
  }

  footer ul {
    margin: 0;
    padding: 0;
    list-style: none;
    justify-self: end;
  }

  footer li {
    padding: 0.2rem 0;
  }

  @media (max-width: 52rem) {
    .inner {
      grid-template-columns: 1fr;
    }

    footer ul {
      justify-self: start;
    }
  }

  /* The links don't fit next to the logo, so they get their own row. */
  @media (max-width: 30rem) {
    header {
      flex-wrap: wrap;
      row-gap: 0.5rem;
    }

    header :global(.logo) {
      height: 1.6rem;
    }

    nav {
      width: 100%;
      justify-content: space-between;
      font-size: 0.9rem;
    }
  }
</style>
