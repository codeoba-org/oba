<script lang="ts">
  import { Form, Link, Seo } from '$oba'
  import type { PageProps } from '$oba/types'

  let { token, works }: PageProps<'login/link/_token'> = $props()
</script>

<Seo title="Log in" />

{#if works}
  <h1>Welcome back</h1>
  <Form action="/login/link/{token}">
    {#snippet children({ processing })}
      <button disabled={processing}>Continue</button>
    {/snippet}
  </Form>
{:else}
  <h1>This link no longer works</h1>
  <p>Links work once, for 15 minutes. <Link href="/login">Get a new one</Link></p>
{/if}
