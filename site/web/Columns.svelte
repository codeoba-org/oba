<!-- Choose what `show` lists, and see what the browser gets. -->
<script lang="ts">
  const row = [
    ['id', 7],
    ['email', 'ada@example.com'],
    ['role', 'user'],
    ['password_hash', '$2a$12$Kx9v…'],
    ['verified_at', '2026-11-02T09:14:00Z'],
  ] as const

  let listed = $state<string[]>(['id', 'email'])

  const toggle = (name: string) => (listed = listed.includes(name) ? listed.filter((other) => other !== name) : row.map(([key]) => key).filter((key) => key === name || listed.includes(key)))
  const sent = $derived(row.filter(([name]) => listed.includes(name)))
</script>

<div class="demo">
  <div class="line">
    <span>show user: [</span>{#each sent as [name], i (name)}<b>:{name}</b>{#if i < sent.length - 1}<span>,&nbsp;</span>{/if}{/each}<span>]</span>
  </div>

  <div class="sides">
    <div>
      <h3>In the table</h3>
      <ul>
        {#each row as [name, value] (name)}
          <li>
            <button type="button" aria-pressed={listed.includes(name)} onclick={() => toggle(name)}>
              <svg viewBox="0 0 16 16" aria-hidden="true"><path d="M8 1L15 8L8 15L1 8Z" /></svg>
              <span>{name}</span><span class="value">{value}</span>
            </button>
          </li>
        {/each}
      </ul>
    </div>
    <div>
      <h3>In the browser</h3>
      <pre aria-live="polite"><code>{JSON.stringify({ user: Object.fromEntries(sent) }, null, 2)}</code></pre>
    </div>
  </div>
</div>

<style>
  .demo {
    color: var(--wool);
    background: var(--walnut);
    border-radius: 10px;
    overflow: hidden;
  }

  .line {
    display: flex;
    flex-wrap: wrap;
    min-height: 4.2rem;
    align-items: center;
    padding: 1rem 1.5rem;
    background: var(--walnut-2);
    font: 500 1.05rem/1.6 var(--mono);
  }

  .line b {
    color: #a9b8f0;
    font-weight: 500;
  }

  .sides {
    display: grid;
    grid-template-columns: 1.15fr 1fr;
    gap: 1.5rem 2rem;
    padding: 1.5rem;
  }

  h3 {
    margin-bottom: 0.75rem;
    font: 600 0.95rem/1.4 var(--body);
    letter-spacing: 0;
    color: #cdbfc2;
  }

  ul {
    margin: 0 -0.6rem;
    padding: 0;
    list-style: none;
  }

  button {
    display: grid;
    grid-template-columns: 1rem 8.6rem minmax(0, 1fr);
    gap: 0.65rem;
    align-items: center;
    width: 100%;
    padding: 0.4rem 0.6rem;
    border: 0;
    border-radius: 5px;
    background: none;
    font: 0.875rem/1.5 var(--mono);
    text-align: left;
  }

  button:hover {
    background: var(--walnut-2);
  }

  .value {
    overflow: hidden;
    color: #b8a7ab;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  svg path {
    fill: none;
    stroke: #b8a7ab;
    stroke-width: 1.5;
  }

  [aria-pressed='true'] svg path {
    fill: var(--weld);
    stroke: var(--weld);
  }

  pre {
    min-height: 11.5rem;
    white-space: pre-wrap;
    overflow-wrap: anywhere;
  }

  @media (max-width: 40rem) {
    .sides {
      grid-template-columns: minmax(0, 1fr);
    }
  }
</style>
