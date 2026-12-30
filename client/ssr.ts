// Turns a page or an email into HTML. Used by Vite in development and by server.ts in production.
import { createInertiaApp } from '@inertiajs/svelte'
import { render as renderSvelte } from 'svelte/server'
import { renderMail } from './mail'
import { resolve } from './pages'

const app = createInertiaApp({ resolve }) as unknown as Promise<
  (page: unknown, render: typeof renderSvelte) => Promise<{ head: string[]; body: string }>
>

export async function render(page: any) {
  if (page.mail) return renderMail(page)
  return (await app)(page, renderSvelte)
}
