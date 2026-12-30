<!-- Wraps every email. Use simple HTML here, because email programs know much less than browsers. -->
<script lang="ts">
  import type { Snippet } from 'svelte'
  import { getSite } from '$oba'

  let { children }: { children: Snippet } = $props()
</script>

<div class="mail">
  {@render children()}
  <p class="footer">{getSite().name}</p>
</div>

<style>
  .mail {
    max-width: 32rem;
    margin: 0 auto;
    padding: 24px;
    color: #1b1f23;
    font: 16px/1.5 system-ui, sans-serif;
  }

  .footer {
    margin-top: 32px;
    color: #5d666f;
    font-size: 14px;
  }
</style>
