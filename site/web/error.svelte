<script lang="ts">
  import Tent from './Tent.svelte'
  let { status, message }: { status: number; message: string } = $props()
</script>

<svelte:head><title>{message} · oba</title></svelte:head>

<main>
  <div class="tent"><Tent /></div>
  <h1>{message}</h1>
  <p>{status === 404 ? 'There is no tent at this address.' : `The answer was ${status}.`} <a href="/">Go to the home page</a> or <a href="/docs">look in the docs</a>.</p>
</main>

<style>
  main {
    display: grid;
    align-content: center;
    justify-items: center;
    gap: 1rem;
    min-height: 100vh;
    padding: 2rem 1.25rem 18vh;
    background: var(--madder) url('/hills.svg') center bottom / max(100%, 70rem) auto no-repeat;
    color: var(--wool);
    text-align: center;
  }

  .tent {
    width: 12rem;
  }

  h1 {
    margin-top: 1rem;
    font-size: clamp(1.6rem, 4vw, 2.6rem);
  }
</style>
