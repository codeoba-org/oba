<!-- The camp on the home page. Each tent is a folder, and its door shows what `access` decides. -->
<script lang="ts">
  import Tent from './Tent.svelte'

  type Folder = { url: string; file: string; code: string }
  let { tents }: { tents: Folder[] } = $props()

  const people = ['Stranger', 'User', 'Admin', 'Program with a token'] as const
  type Person = (typeof people)[number]

  // The same answers as lib/oba/access.rb. Everything that isn't here is let in.
  const refused: Record<string, Partial<Record<Person, string>>> = {
    '/': {},
    '/login': { User: 'is already logged in, so goes to /', Admin: 'is already logged in, so goes to /' },
    '/notes': { Stranger: 'is sent to /login', 'Program with a token': 'is sent to /login. Tokens only work in api/' },
    '/reports': { Stranger: 'is sent to /login', User: 'gets 403', 'Program with a token': 'is sent to /login. Tokens only work in api/' },
    '/api/notes': { Stranger: 'gets 401', User: 'gets 401. The API takes tokens, not cookies', Admin: 'gets 401. The API takes tokens, not cookies' },
  }
  const sizes: Record<string, number> = { '/': 1.02, '/login': 0.8, '/notes': 1.3, '/reports': 0.92, '/api/notes': 1.08 }

  let person = $state<Person>('Stranger')
  let chosen = $state('/notes')

  const folder = $derived(tents.find((tent) => tent.url === chosen)!)
  const answer = $derived(refused[chosen][person] ?? 'comes in')
</script>

<section class="camp" aria-label="An example app">
  <fieldset>
    <legend>Who is at the door?</legend>
    {#each people as name (name)}
      <label><input type="radio" name="person" value={name} bind:group={person} /><span>{name}</span></label>
    {/each}
  </fieldset>

  <div class="land">
    {#each tents as { url } (url)}
      <button type="button" aria-pressed={chosen === url} onclick={() => (chosen = url)} style:--size={sizes[url]}>
        <span class="tent"><Tent open={!refused[url][person]} /></span>
        <span class="url">{url}</span>
        <span class="visually-hidden">{refused[url][person] ? 'closed' : 'open'}</span>
      </button>
    {/each}
  </div>

  <div class="ground">
    <div class="inside">
      <p class="answer" aria-live="polite">
        <strong>GET {folder.url}</strong>
        <span>{person === 'Admin' ? 'An' : 'A'} {person.toLowerCase()} {answer}.</span>
      </p>
      <div>
        <p class="file">{folder.file}</p>
        <!-- eslint-disable-next-line svelte/no-at-html-tags : made by models/code.rb -->
        <pre><code>{@html folder.code}</code></pre>
      </div>
    </div>
  </div>
</section>

<style>
  fieldset {
    display: flex;
    flex-wrap: wrap;
    gap: 0.5rem;
    align-items: center;
    margin: 0;
    padding: 0 var(--gutter);
    border: 0;
  }

  legend {
    float: left;
    margin-right: 0.75rem;
    padding: 0;
    font-weight: 600;
  }

  label span {
    display: block;
    padding: 0.4rem 0.95rem;
    border: 1.5px solid var(--madder-line);
    border-radius: 99px;
    background: var(--madder);
    cursor: pointer;
  }

  label:hover span {
    border-color: var(--wool);
  }

  label input {
    position: absolute;
    opacity: 0;
  }

  label input:checked + span {
    border-color: var(--weld);
    background: var(--weld);
    color: var(--walnut);
    font-weight: 600;
  }

  label input:focus-visible + span {
    outline: 2px solid var(--wool);
    outline-offset: 3px;
  }

  .land {
    display: flex;
    align-items: flex-end;
    justify-content: space-between;
    max-width: 90rem;
    margin: 0 auto;
    padding: clamp(1.5rem, 4vw, 3.5rem) var(--gutter) 0;
  }

  .land button {
    position: relative;
    flex: var(--size) 1 0;
    display: flex;
    flex-direction: column;
    align-items: center;
    padding: 0;
    border: 0;
    background: none;
  }

  .tent {
    display: block;
    width: 88%;
    transition: transform 0.5s var(--ease);
  }

  .land button:hover .tent {
    transform: translateY(-4px);
  }

  .land button:focus-visible {
    outline-color: var(--wool);
  }

  .url {
    width: 100%;
    padding: 0.7rem 0.25rem 0.8rem;
    background: var(--walnut);
    color: var(--wool-soft);
    font: 500 clamp(0.8rem, 1.3vw, 1rem) / 1.4 var(--mono);
    text-align: center;
  }

  [aria-pressed='true'] .url {
    color: var(--weld);
    text-decoration: underline;
    text-decoration-thickness: 2px;
    text-underline-offset: 0.45em;
  }

  .ground {
    position: relative;
    background: var(--walnut);
    color: var(--wool);
  }

  /* The ground reaches the edges of the window behind the names of the tents. */
  .ground::before {
    content: '';
    position: absolute;
    z-index: 0;
    inset: -3.05rem 0 100%;
    background: var(--walnut);
  }

  .land button {
    z-index: 1;
  }

  .inside {
    display: grid;
    grid-template-columns: minmax(0, 5fr) minmax(0, 7fr);
    gap: 1.5rem clamp(2rem, 6vw, 6rem);
    max-width: 90rem;
    min-height: 17.5rem;
    margin: 0 auto;
    padding: 2.25rem var(--gutter) 3rem;
  }

  .answer strong {
    display: block;
    margin-bottom: 0.4rem;
    font: 500 1rem/1.4 var(--mono);
    color: var(--weld);
  }

  .answer span {
    font: 600 clamp(1.15rem, 2vw, 1.6rem) / 1.3 var(--display);
    letter-spacing: -0.02em;
  }

  .file {
    margin-bottom: 0.75rem;
    color: #bfaeb2;
    font: 0.875rem/1.4 var(--mono);
  }

  @media (max-width: 44rem) {
    .land {
      flex-wrap: wrap;
      justify-content: center;
      padding-inline: 0.75rem;
    }

    .land button {
      flex: 0 0 33.33%;
    }

    .land button:nth-child(n + 4) {
      flex-basis: 50%;
      padding-top: 1.75rem;
    }

    .land button:nth-child(n + 4) .tent {
      width: 58%;
    }

    .url {
      background: none;
      color: var(--wool);
      padding-block: 0.5rem;
    }

    .land button:nth-child(n + 4) .url {
      background: var(--walnut);
    }

    .ground::before {
      top: -2.2rem;
    }

    .inside {
      grid-template-columns: minmax(0, 1fr);
      min-height: 25rem;
      align-content: start;
    }
  }
</style>
