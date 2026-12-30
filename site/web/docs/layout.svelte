<script lang="ts">
  import type { Snippet } from 'svelte'
  let { children }: { children: Snippet } = $props()
</script>

<div class="docs">{@render children()}</div>

<style>
  .docs {
    display: grid;
    grid-template-columns: 14.5rem minmax(0, 46rem) minmax(0, 13rem);
    gap: 0 clamp(2rem, 4vw, 4.5rem);
    justify-content: center;
    max-width: 90rem;
    margin: 0 auto;
    padding: 2.5rem var(--gutter) 6rem;
  }

  @media (max-width: 75rem) {
    .docs {
      grid-template-columns: 14.5rem minmax(0, 46rem);
    }
  }

  @media (max-width: 56rem) {
    .docs {
      grid-template-columns: minmax(0, 1fr);
      gap: 2.5rem;
      padding-top: 1.5rem;
    }
  }
</style>
