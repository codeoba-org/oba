// Turns mail/*.svelte into HTML for an email. Runs only on the server.
import type { Component } from 'svelte'
import { render } from 'svelte/server'
import Layout from './MailLayout.svelte'

type Mail = { mail: string; props: Record<string, unknown>; locale: string; site: Record<string, string> }

const mails = import.meta.glob<{ default: Component<any> }>('/mail/**/*.svelte')

export async function renderMail({ mail, props, locale, site }: Mail) {
  const load = mails[`/mail/${mail}.svelte`]
  if (!load) throw new Error(`mail/${mail}.svelte does not exist`)
  const component = (await load()).default as any
  // On the server a component is a function. `<Mail {...props} />` would copy the props and lose the check below.
  const Mail = (renderer: unknown) => component(renderer, strict(mail, props))
  const layout = mails['/mail/layout.svelte']
  const { head, body } = await render(Layout, {
    props: { Mail: Mail as any, Layout: layout && (await layout()).default },
    // getSite, getLocale and t read these, because an email has no page.
    context: new Map([['oba.mail', { site, locale }]]),
  })
  return { head: clean(head), body: clean(body) }
}

// An email can't be taken back, so a prop that Ruby forgot to pass is an error and not an empty space.
function strict(mail: string, props: Record<string, unknown>) {
  return new Proxy(props, {
    get(all, name) {
      if (typeof name === 'string' && !(name in all) && !name.startsWith('$$')) {
        throw new Error(`mail/${mail}.svelte uses "${name}", but send_mail got no "${name}:". Pass nil if it has no value.`)
      }
      return Reflect.get(all, name)
    },
  })
}

// Svelte leaves comments for the browser, and source maps in development. Conditional comments for Outlook stay.
const clean = (html: string) => html.replace(/<!--(?!\[if|<!\[endif)[\s\S]*?-->|\/\*# sourceMappingURL=.*?\*\//g, '').trim()
