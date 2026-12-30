<script lang="ts">
  let { code }: { code: string } = $props()
</script>

<p>Use this code to choose a new password. It works once, for an hour.</p>
<p class="code">{code}</p>
<p>If you did not ask for it, you can ignore this email. Your password stays the same.</p>

<style>
  .code {
    font-family: ui-monospace, Menlo, monospace;
    font-weight: 600;
    word-break: break-all;
  }
</style>
