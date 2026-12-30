// Finds the Svelte file of a page, and the layouts of its folder and the folders above it.
import type { Component } from 'svelte'

type Module = { default: Component<any> }

const pages = import.meta.glob<Module>(['/web/page.svelte', '/web/**/page.svelte', '/web/error.svelte'])
const layouts = import.meta.glob<Module>(['/web/layout.svelte', '/web/**/layout.svelte'])

export async function resolve(name: string) {
  const isError = name === 'error'
  const folder = name === '/' ? '' : `${name}/`
  const load = pages[isError ? '/web/error.svelte' : `/web/${folder}page.svelte`]
  if (!load) throw new Error(`web/${folder}page.svelte does not exist`)

  // The error page has no layout, so a broken layout can't break it too.
  const parts = isError ? [] : ['', ...folder.split('/').filter(Boolean)]
  const files = parts
    .map((_, i) => `/web${parts.slice(0, i + 1).join('/')}/layout.svelte`)
    .filter((file) => layouts[file])

  const [page, ...around] = await Promise.all([load(), ...files.map((file) => layouts[file]())])
  return { default: page.default, layout: around.map((module) => module.default) } as any
}
