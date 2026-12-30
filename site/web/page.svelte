<script lang="ts">
  import { Link, Seo } from '$oba'
  import type { PageProps } from '$oba/types'
  import Camp from './Camp.svelte'
  import Columns from './Columns.svelte'

  let { tents, hello, box, source }: PageProps<'/'> = $props()
</script>

<Seo title="oba, a full stack framework for Ruby and Svelte" />

<div class="hero">
  <div class="opening">
    <h1>Ruby and Svelte, one folder per page</h1>
    <div>
      <p>
        oba is a full stack framework. Ruby owns the URLs, the data and the rules. Svelte draws the pages. Every door is closed until you
        open it.
      </p>
      <p class="actions">
        <Link href="/docs/start" class="button">Build your first app</Link>
        <Link href="/docs/overview">How it works</Link>
      </p>
    </div>
  </div>
  <Camp {tents} />
</div>

<section class="hello">
  <div class="text">
    <h2>Two short files make a page</h2>
    <p>
      The folder <code>web/hello</code> answers <code>/hello</code>. Ruby says who may open the page and what it shows. Svelte says what it looks
      like, and knows the types.
    </p>
    <p>There is no controller, no list of routes and no API between the two.</p>
  </div>
  {#each hello as { file, code } (file)}
    <figure>
      <figcaption>{file}</figcaption>
      <pre><code>{@html code}</code></pre>
    </figure>
  {/each}
</section>

<section class="show">
  <div class="text">
    <h2>The browser gets what you list</h2>
    <p>
      <code>show</code> is the whole list of what leaves the server. Add a column to the table next year, and it stays private until somebody writes
      its name here.
    </p>
    <p>Try it: choose columns.</p>
  </div>
  <Columns />
</section>

<section class="box">
  <h2>Already in the tent</h2>
  <p class="lead">You won't spend the first week choosing libraries. Each of these is part of oba, and each is about one line.</p>
  <ul>
    {#each box as { want, code, doc } (want)}
      <li>
        <Link href="/docs/{doc}">{want}</Link>
        <pre><code>{@html code}</code></pre>
      </li>
    {/each}
  </ul>
</section>

<section class="start">
  <div class="text">
    <h2>Put it up in a minute</h2>
    <p>You need Ruby 3.4 and Node 22. <code>oba new</code> writes an app with login, an example, tests and a Dockerfile. All of it is yours to change.</p>
    <p>oba is a beta and isn't on RubyGems yet, so for now it runs from its source folder.</p>
    <p><Link href="/docs/start">Follow the first app, step by step</Link></p>
  </div>
  <pre><code><b>$ oba new my-shop</b>

<i class="info">INFO</i>  Creating My Shop in my-shop

Writing files ................. <i>14ms</i> DONE
Installing gems ............... <i>1.4s</i> DONE
Installing npm packages ...... <i>10.3s</i> DONE
Preparing the database ....... <i>819ms</i> DONE

<b>$ cd my-shop && oba dev</b>

<i class="info">INFO</i>  My Shop is running

<em>➜</em> App     http://localhost:3000
<em>➜</em> Admin   http://localhost:3000/admin
<em>➜</em> Debug   http://localhost:3000/_oba
<em>➜</em> Mail    http://localhost:3000/_oba/mail</code></pre>
</section>

<section class="agents">
  <div class="text">
    <h2>Your AI agent hasn't read about oba. Tell it.</h2>
    <p>
      Without help, agents write Rails controllers. <code>oba add skills</code> gives Claude Code, Codex and others three short texts, and points them to
      the docs that come with your version.
    </p>
    <p><Link href="/docs/agents">Working with agents</Link></p>
  </div>
  <dl>
    <div>
      <dt>oba</dt>
      <dd>Builds pages, forms, jobs and tests the way oba wants them.</dd>
    </div>
    <div>
      <dt>oba-review</dt>
      <dd>Looks for what tests miss, such as a page that shows someone else's data.</dd>
    </div>
    <div>
      <dt>oba-launch</dt>
      <dd>Goes through settings, proxy, email and backups before you go online.</dd>
    </div>
  </dl>
</section>

<section class="fit">
  <div class="text">
    <h2>Is it for you?</h2>
    <p>It fits a product with accounts, forms and data, made by one person or a small team who want to read all of their code.</p>
    <h3>Take something else if you need</h3>
    <ul>
      <li>teams with detailed permissions: a user has one role</li>
      <li>two-factor login or passkeys</li>
      <li>a server without Node</li>
      <li>a framework with years behind it</li>
    </ul>
  </div>
  <figure>
    <figcaption>This site is an oba app. The file behind its docs: web/docs/_page/page.rb</figcaption>
    <pre><code>{@html source}</code></pre>
  </figure>
</section>

<style>
  /* The hills stand on the dark ground at the end of Camp.svelte, which hides their feet. */
  .hero {
    background: var(--madder) url('/hills.svg') center bottom 15rem / max(100%, 72rem) auto no-repeat;
    color: var(--wool);
  }

  .opening {
    display: grid;
    grid-template-columns: minmax(0, 7fr) minmax(0, 5fr);
    gap: 1.5rem clamp(2rem, 6vw, 6rem);
    align-items: end;
    max-width: 90rem;
    margin: 0 auto;
    padding: clamp(2rem, 5vw, 4rem) var(--gutter) clamp(2rem, 4vw, 3rem);
  }

  h1 {
    font-size: clamp(2.1rem, 5vw, 4.4rem);
    font-weight: 700;
    line-height: 1.04;
    letter-spacing: -0.035em;
  }

  .opening p {
    max-width: 34rem;
    font-size: 1.125rem;
  }

  .opening .actions {
    display: flex;
    flex-wrap: wrap;
    gap: 0.75rem 1.75rem;
    align-items: center;
    margin-top: 1.4rem;
    font-weight: 600;
  }

  .actions :global(.button) {
    padding: 0.8rem 1.5rem;
    border-radius: 8px;
    background: var(--wool);
    color: var(--madder-deep);
    text-decoration: none;
    transition: background 0.2s;
  }

  .actions :global(.button:hover) {
    background: var(--weld);
    color: var(--walnut);
  }

  section {
    padding: clamp(4rem, 8vw, 7.5rem) max(var(--gutter), (100% - 90rem) / 2 + var(--gutter));
  }

  h2 {
    font-size: clamp(1.6rem, 3vw, 2.6rem);
  }

  .text {
    max-width: 30rem;
  }

  .text p,
  .lead {
    margin-top: 1.1rem;
    font-size: 1.0625rem;
  }

  .text code {
    font-size: 0.92em;
    white-space: nowrap;
  }

  .text :global(p > a) {
    font-weight: 600;
  }

  figure {
    margin: 0;
    min-width: 0;
    border-radius: 10px;
    background: var(--walnut);
    overflow: hidden;
  }

  figcaption {
    padding: 0.8rem 1.4rem;
    background: var(--walnut-2);
    color: #cdbfc2;
    font: 0.85rem/1.5 var(--mono);
  }

  figure pre {
    padding: 1.2rem 1.4rem 1.5rem;
  }

  .hello {
    display: grid;
    grid-template-columns: minmax(0, 1fr) minmax(0, 1fr);
    gap: 1.5rem;
    background: var(--paper);
  }

  .hello .text {
    grid-column: 1 / -1;
    display: grid;
    grid-template-columns: subgrid;
    column-gap: inherit;
    max-width: none;
    margin-bottom: 1.5rem;
  }

  .hello h2 {
    grid-column: 1 / -1;
  }

  .hello .text p {
    max-width: 34rem;
  }

  .show {
    display: grid;
    grid-template-columns: minmax(0, 5fr) minmax(0, 7fr);
    gap: 2.5rem clamp(2rem, 6vw, 6rem);
    align-items: center;
    background: var(--weld);
    color: var(--walnut);
  }

  .box {
    background: var(--paper);
  }

  .box .lead {
    max-width: 38rem;
  }

  .box ul {
    margin: 2.5rem 0 0;
    padding: 0;
    list-style: none;
    border-bottom: 1px solid var(--line);
  }

  .box li {
    display: grid;
    grid-template-columns: minmax(0, 5fr) minmax(0, 7fr);
    gap: 0.4rem clamp(1rem, 4vw, 4rem);
    align-items: center;
    padding: 0.55rem 0;
    border-top: 1px solid var(--line);
  }

  .box li > :global(a) {
    padding: 0.4rem 0;
    font-size: 1.15rem;
    font-weight: 600;
    text-decoration-color: transparent;
  }

  .box li > :global(a:hover) {
    color: var(--accent);
    text-decoration-color: currentColor;
  }

  .box pre {
    justify-self: start;
    max-width: 100%;
    padding: 0.4rem 0.85rem;
    border-radius: 6px;
    background: var(--walnut);
  }

  .start {
    display: grid;
    grid-template-columns: minmax(0, 5fr) minmax(0, 7fr);
    gap: 2.5rem clamp(2rem, 6vw, 6rem);
    align-items: center;
    background: var(--indigo);
    color: var(--wool);
  }

  .start pre {
    color: var(--indigo-soft);
    font-size: clamp(0.72rem, 1.25vw, 0.98rem);
  }

  .start pre b {
    color: var(--wool);
    font-weight: 600;
  }

  .start pre i {
    font-style: normal;
  }

  .start pre em {
    color: var(--weld);
    font-style: normal;
  }

  .start .info {
    padding: 0.1em 0.5em;
    background: var(--weld);
    color: var(--walnut);
    font-weight: 600;
  }

  .agents {
    display: grid;
    grid-template-columns: minmax(0, 1fr) minmax(0, 1fr);
    gap: 2.5rem clamp(2rem, 6vw, 6rem);
    background: var(--panel);
  }

  dl {
    margin: 0;
  }

  dl div {
    padding: 1.1rem 0;
    border-top: 1px solid var(--line);
  }

  dl div:first-child {
    padding-top: 0;
    border: 0;
  }

  dt {
    color: var(--accent);
    font: 600 1.25rem/1.4 var(--display);
    letter-spacing: -0.02em;
  }

  dd {
    margin: 0.2rem 0 0;
    font-size: 1.0625rem;
  }

  .fit {
    display: grid;
    grid-template-columns: minmax(0, 5fr) minmax(0, 7fr);
    gap: 2.5rem clamp(2rem, 6vw, 6rem);
    align-items: center;
    background: var(--paper);
  }

  .fit h3 {
    margin-top: 2rem;
    font: 600 1.0625rem/1.4 var(--body);
    letter-spacing: 0;
  }

  .fit ul {
    margin: 0.5rem 0 0;
    padding-left: 1.2rem;
  }

  .fit li::marker {
    color: var(--accent);
  }

  @media (max-width: 44rem) {
    .hero {
      background-position: center bottom 24rem;
    }
  }

  @media (max-width: 56rem) {
    .opening,
    .hello,
    .show,
    .start,
    .agents,
    .fit {
      grid-template-columns: minmax(0, 1fr);
    }

    .box li {
      grid-template-columns: minmax(0, 1fr);
      padding: 0.9rem 0;
    }

    .box pre {
      white-space: pre-wrap;
      overflow-wrap: anywhere;
    }
  }
</style>
