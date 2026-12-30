<script lang="ts">
  let { link }: { link: string } = $props()
</script>

<p>Open this link to choose a new password. It works once, for an hour.</p>
<p><a href={link}>Choose a new password</a></p>
<p>If you did not ask for it, you can ignore this email. Your password stays the same.</p>
