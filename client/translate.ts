// t('notes.count', { count: 3 }) reads the same locales/*.json files as Ruby.
import { usePage } from '@inertiajs/svelte'
import { mailContext } from './context'

type Texts = { [key: string]: string | Texts }
const files = import.meta.glob<Record<string, Texts>>('/locales/*.json', { eager: true, import: 'default' })
const locales: Record<string, Texts> = Object.assign({}, ...Object.values(files))

function find(locale: string, key: string, count?: number): string | undefined {
  let value: string | Texts | undefined = locales[locale]
  for (const part of key.split('.')) value = typeof value === 'object' ? value[part] : undefined
  if (typeof value === 'object' && count !== undefined) {
    value = value[new Intl.PluralRules(locale).select(count)] ?? value.other
  }
  return typeof value === 'string' ? value : undefined
}

export function t(key: string, values: Record<string, string | number> = {}): string {
  const locale = String(mailContext()?.locale ?? (usePage().props as any).locale ?? 'en')
  const count = typeof values.count === 'number' ? values.count : undefined
  const text = find(locale, key, count) ?? find('en', key, count) ?? key
  return text.replace(/%\{(\w+)\}/g, (all, name) => (name in values ? String(values[name]) : all))
}
