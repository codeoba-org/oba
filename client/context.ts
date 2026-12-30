// What an email knows about the site. Pages get the same values as props.
import { getContext, hasContext } from 'svelte'

type MailContext = { site: { name: string; description: string; url: string }; locale: string }

export function mailContext() {
  // The browser never draws emails, and there getContext would fail in event handlers.
  if (!import.meta.env.SSR || !hasContext('oba.mail')) return undefined
  return getContext<MailContext>('oba.mail')
}
