<script lang="ts">
  let { link }: { link: string } = $props()
</script>

<p>Open this link to log in. It works once, for 15 minutes.</p>
<p><a href={link}>Log in</a></p>
<p>If you did not ask for it, you can ignore this email.</p>
