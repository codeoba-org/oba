<script lang="ts">
  import { Form, Link, Seo } from '$oba'
  import type { PageProps } from '$oba/types'

  let { note }: PageProps<'notes/_id'> = $props()
</script>

<Seo title="Note" />

<p><Link href="/notes">All notes</Link></p>
<h1>{note.text}</h1>
<p class="soft"><time datetime={note.created_at}>{note.created_at.slice(0, 10)}</time></p>

<Form action="/notes/{note.id}" method="delete">
  {#snippet children({ processing })}
    <button class="quiet" disabled={processing}>Delete note</button>
  {/snippet}
</Form>

<style>
  h1 {
    overflow-wrap: anywhere;
  }
</style>
