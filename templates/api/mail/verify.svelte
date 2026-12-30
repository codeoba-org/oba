<script lang="ts">
  import { getSite } from '$oba'

  let { code }: { code: string } = $props()
</script>

<p>Someone made an account at {getSite().name} with this email. If it was you, verify it with this code:</p>
<p class="code">{code}</p>
<p>If it was not you, you can ignore this email.</p>

<style>
  .code {
    font-family: ui-monospace, Menlo, monospace;
    font-weight: 600;
    word-break: break-all;
  }
</style>
