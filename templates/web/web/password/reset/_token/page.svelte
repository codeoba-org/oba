<script lang="ts">
  import { Form, Link, Seo } from '$oba'
  import type { PageProps } from '$oba/types'

  let { token, works }: PageProps<'password/reset/_token'> = $props()
</script>

<Seo title="Choose a new password" />

<div class="narrow">
  {#if works}
    <h1>Choose a new password</h1>
    <Form action="/password/reset/{token}">
      {#snippet children({ errors, processing })}
        <label>
          New password, at least 10 characters
          <input name="password" type="password" autocomplete="new-password" minlength="10" required />
          {#if errors.password}<p class="error">{errors.password}</p>{/if}
        </label>
        <button disabled={processing}>Save password</button>
      {/snippet}
    </Form>
  {:else}
    <h1>This link no longer works</h1>
    <p>Links work once, for an hour. <Link href="/password/forgot">Get a new one</Link></p>
  {/if}
</div>
