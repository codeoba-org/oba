<script lang="ts">
  import { Form, Seo } from '$oba'
  import type { PageProps } from '$oba/types'

  let { subscribed }: PageProps<'pricing'> = $props()
</script>

<Seo title="Pricing" />

<h1>Pricing</h1>

{#if subscribed}
  <p>You are on the Pro plan.</p>
  <Form action="/billing/portal"><button>Manage subscription</button></Form>
{:else}
  <h2>Pro</h2>
  <p>Describe what Pro includes, and what it costs.</p>
  <Form action="/billing/checkout">
    <input type="hidden" name="plan" value="pro" />
    <button>Choose Pro</button>
  </Form>
{/if}
