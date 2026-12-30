// What Svelte files import from '$oba'.
import { usePage, useForm as inertiaForm, router } from '@inertiajs/svelte'
import { mailContext } from './context'
import type { SharedProps } from '$oba/types'

export { Link, router } from '@inertiajs/svelte'
export { default as Form } from './Form.svelte'
export { default as Seo } from './Seo.svelte'
export { default as Pagination } from './Pagination.svelte'
export { t } from './translate'
export { live, socket, stream } from './realtime'

type Site = { name: string; description: string; url: string }

const props = () => usePage().props as Record<string, any>

/** The data from web/shared.rb. Read it inside the component: `const shared = $derived(getShared())` */
export const getShared = () => props().shared as SharedProps

/** Messages from `redirect "/", notice: "Saved"`. */
export const getFlash = () => ((usePage() as any).flash ?? {}) as Record<string, string | undefined>

/** The site's name, description and url from app.rb. Works in emails too. */
export const getSite = () => (mailContext()?.site ?? props().site) as Site
export const getLocale = () => (mailContext()?.locale ?? props().locale) as string

/** The address of the open page, such as "/notes?page=2". */
export const getUrl = () => usePage().url

/** Changes the language and loads the page again. */
export function setLocale(locale: string) {
  document.cookie = `locale=${encodeURIComponent(locale)}; path=/; max-age=31536000; samesite=lax`
  router.reload()
}

/**
 * A form whose values live in code. Most forms are simpler with <Form>.
 *   const form = useForm('/notes', { text: '' })
 *   form.text; form.errors.text; form.send()
 */
export function useForm<Data extends Record<string, any>>(
  action: string,
  data: Data,
  method: 'post' | 'put' | 'patch' | 'delete' = 'post',
) {
  const form = inertiaForm(data as any) as any
  // The error bag keeps these errors apart from other forms on the page.
  form.send = (options = {}) => form[method](action, { errorBag: action, preserveScroll: true, ...options })
  return form as Data & {
    errors: Partial<Record<keyof Data | 'form', string>>
    processing: boolean
    isDirty: boolean
    recentlySuccessful: boolean
    reset: (...fields: (keyof Data)[]) => void
    clearErrors: (...fields: (keyof Data)[]) => void
    send: (options?: Record<string, unknown>) => void
  }
}
