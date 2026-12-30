<!-- Links to the previous and next page of a list made with Oba::Pagination. -->
<script lang="ts">
  import { Link } from '@inertiajs/svelte'
  import { getUrl } from './index'

  let {
    pages,
    previous = 'Previous',
    next = 'Next',
  }: { pages: { current: number; last: number; total: number }; previous?: string; next?: string } = $props()

  // Keeps the other parts of the query, such as a search.
  function address(page: number) {
    const [path, query] = getUrl().split('?')
    const values = new URLSearchParams(query)
    values.set('page', String(page))
    return `${path}?${values}`
  }
</script>

{#if pages.last > 1}
  <nav class="pagination" aria-label="Pages">
    {#if pages.current > 1}<Link href={address(pages.current - 1)} rel="prev">{previous}</Link>{/if}
    <span>{pages.current} / {pages.last}</span>
    {#if pages.current < pages.last}<Link href={address(pages.current + 1)} rel="next">{next}</Link>{/if}
  </nav>
{/if}
