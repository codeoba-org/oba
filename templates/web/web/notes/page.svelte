<script lang="ts">
  import { Form, Link, Pagination, Seo } from '$oba'
  import type { PageProps } from '$oba/types'

  let { notes, pages }: PageProps<'notes'> = $props()
</script>

<Seo title="Notes" />

<h1>Notes</h1>

<Form action="/notes" clear>
  {#snippet children({ errors, processing })}
    <label>
      New note
      <input name="text" maxlength="500" autocomplete="off" aria-invalid={!!errors.text} />
      {#if errors.text}<p class="error">{errors.text}</p>{/if}
    </label>
    <button disabled={processing}>Save note</button>
  {/snippet}
</Form>

{#if notes.length === 0}
  <p class="soft">Your notes will appear here.</p>
{:else}
  <ul>
    {#each notes as note (note.id)}
      <li><Link href="/notes/{note.id}">{note.text}</Link></li>
    {/each}
  </ul>
  <Pagination {pages} />
{/if}

<style>
  ul {
    margin: 2rem 0 0;
    padding: 0;
    list-style: none;
  }

  li {
    padding: 0.75rem 0;
    border-top: 1px solid var(--line);
    overflow-wrap: anywhere;
  }
</style>
