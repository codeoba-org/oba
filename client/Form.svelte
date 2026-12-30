<!--
  A form that posts to an action and shows its errors. It also works before JavaScript has loaded.

  <Form action="/notes">
    {#snippet children({ errors, processing })}
      <input name="text" />
      {#if errors.text}<p>{errors.text}</p>{/if}
    {/snippet}
  </Form>
-->
<script lang="ts">
  import { Form as InertiaForm, page } from '@inertiajs/svelte'
  import type { Snippet } from 'svelte'

  type State = {
    errors: Record<string, string>
    processing: boolean
    isDirty: boolean
    recentlySuccessful: boolean
    progress: { percentage?: number } | null
    reset: (...fields: string[]) => void
  }

  let {
    action,
    method = 'post',
    clear = false,
    children: content,
    ...rest
  }: {
    action: string
    method?: 'post' | 'put' | 'patch' | 'delete'
    /** Empties the fields after success. */
    clear?: boolean
    children: Snippet<[State]>
    [attribute: string]: unknown
  } = $props()

  // HTML forms only know GET and POST, so the server reads the real method from the address.
  const url = $derived(method === 'post' ? action : `${action}${action.includes('?') ? '&' : '?'}_method=${method}`)

  // Without JavaScript the browser loads the page again, and the errors of this form come with it.
  const bags = page.props?.errors as unknown as Record<string, Record<string, string>> | undefined
  // svelte-ignore state_referenced_locally
  let loaded = $state.raw(bags?.[action.split('?')[0]] ?? {})
</script>

<!-- The error bag has the form's address, so several forms on one page keep their errors apart. -->
<InertiaForm action={url} method="post" errorBag={action} resetOnSuccess={clear} options={{ preserveScroll: true }} {...rest} onStart={() => (loaded = {})}>
  {#snippet children(state: any)}
    {@render content({ ...state, errors: { ...loaded, ...state.errors } })}
  {/snippet}
</InertiaForm>
