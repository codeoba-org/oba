<!-- Puts an email into the app's mail/layout.svelte, if there is one. -->
<script lang="ts">
  import type { Component, Snippet } from 'svelte'

  let { Mail, Layout }: { Mail: Component; Layout?: Component<{ children: Snippet }> } = $props()
</script>

{#if Layout}
  <Layout><Mail /></Layout>
{:else}
  <Mail />
{/if}
