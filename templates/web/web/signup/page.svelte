<script lang="ts">
  import { Form, Link, Seo } from '$oba'
</script>

<Seo title="Sign up" />

<div class="narrow">
  <h1>Sign up</h1>
  <Form action="/signup">
    {#snippet children({ errors, processing })}
      {#if errors.form}<p class="error" role="alert">{errors.form}</p>{/if}
      <label>
        Email
        <input name="email" type="email" autocomplete="username" required />
        {#if errors.email}<p class="error">{errors.email}</p>{/if}
      </label>
      <label>
        Password, at least 10 characters
        <input name="password" type="password" autocomplete="new-password" minlength="10" required />
        {#if errors.password}<p class="error">{errors.password}</p>{/if}
      </label>
      <button disabled={processing}>Create account</button>
    {/snippet}
  </Form>
  <p>Already have an account? <Link href="/login">Log in</Link></p>
</div>
