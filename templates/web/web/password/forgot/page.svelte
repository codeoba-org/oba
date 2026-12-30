<script lang="ts">
  import { Form, Seo } from '$oba'
</script>

<Seo title="Forgot your password?" />

<div class="narrow">
  <h1>Forgot your password?</h1>
  <Form action="/password/forgot">
    {#snippet children({ errors, processing })}
      {#if errors.form}<p class="error" role="alert">{errors.form}</p>{/if}
      <label>
        Email
        <input name="email" type="email" autocomplete="username" required />
        {#if errors.email}<p class="error">{errors.email}</p>{/if}
      </label>
      <button disabled={processing}>Email me a link</button>
    {/snippet}
  </Form>
</div>
