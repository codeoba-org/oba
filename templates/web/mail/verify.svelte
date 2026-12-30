<script lang="ts">
  import { getSite } from '$oba'

  let { link }: { link: string } = $props()
</script>

<p>Someone made an account at {getSite().name} with this email. If it was you, verify it:</p>
<p><a href={link}>Verify my email</a></p>
<p>If it was not you, you can ignore this email.</p>
