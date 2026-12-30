<script lang="ts">
  import { Seo, stream } from '$oba'

  let question = $state('')
  let answer = $state('')
  let error = $state('')
  let running = $state<AbortController>()

  async function ask(event: SubmitEvent) {
    event.preventDefault()
    answer = error = ''
    running = new AbortController()
    try {
      const end = await stream('/ask/answer', { question }, (text) => (answer += text), { signal: running.signal })
      if (end.finish !== 'complete') error = 'The answer is not complete.'
    } catch (problem) {
      if (!running.signal.aborted) error = (problem as Error).message
    } finally {
      running = undefined
    }
  }
</script>

<Seo title="Ask" />

<h1>Ask about your notes</h1>

<form onsubmit={ask}>
  <label>
    Question
    <input bind:value={question} required maxlength="2000" autocomplete="off" />
  </label>
  {#if running}
    <button type="button" onclick={() => running?.abort()}>Stop</button>
  {:else}
    <button>Ask</button>
  {/if}
</form>

<p class="answer" aria-live="polite">{answer}</p>
{#if error}<p class="error" role="alert">{error}</p>{/if}

<style>
  .answer {
    white-space: pre-wrap;
    overflow-wrap: anywhere;
  }
</style>
