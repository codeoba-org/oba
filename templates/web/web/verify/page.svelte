<script lang="ts">
  import { Form, Seo } from '$oba'
  import type { PageProps } from '$oba/types'

  let { email, verified }: PageProps<'verify'> = $props()
</script>

<Seo title="Verify your email" />

{#if verified}
  <h1>Your email is verified</h1>
{:else}
  <h1>Verify your email</h1>
  <p>We sent a link to {email}. Open it on this device while you are logged in.</p>
  <Form action="/verify">
    {#snippet children({ errors, processing })}
      {#if errors.form}<p class="error" role="alert">{errors.form}</p>{/if}
      <button class="quiet" disabled={processing}>Send it again</button>
    {/snippet}
  </Form>
{/if}
