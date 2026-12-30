<script lang="ts">
  import { Form, Seo } from '$oba'
  import type { PageProps } from '$oba/types'

  let { has_password }: PageProps<'login/confirm'> = $props()
</script>

<Seo title="Confirm it's you" />

<div class="narrow">
  <h1>Confirm it's you</h1>
  {#if has_password}
    <p>This page needs your password again.</p>
    <Form action="/login/confirm">
      {#snippet children({ errors, processing })}
        {#if errors.form}<p class="error" role="alert">{errors.form}</p>{/if}
        <label>
          Password
          <input name="password" type="password" autocomplete="current-password" required />
          {#if errors.password}<p class="error">{errors.password}</p>{/if}
        </label>
        <button disabled={processing}>Continue</button>
      {/snippet}
    </Form>
  {:else}
    <p>Your login is too old for this page. Log out, then log in again.</p>
    <Form action="/logout">
      {#snippet children()}<button>Log out</button>{/snippet}
    </Form>
  {/if}
</div>
