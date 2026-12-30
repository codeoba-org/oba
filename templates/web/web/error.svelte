<script lang="ts">
  let { status, message }: { status: number; message: string } = $props()
</script>

<svelte:head><title>{status}</title></svelte:head>

<main>
  <h1>{message}</h1>
  <p><a href="/">Go to the home page</a></p>
</main>

<style>
  main {
    max-width: 44rem;
    margin: 20vh auto 0;
    padding: 1.25rem;
  }
</style>
