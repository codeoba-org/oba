// Vite settings for an oba app. vite.config.ts only needs: export default { plugins: [oba()] }
import { svelte } from '@sveltejs/vite-plugin-svelte'
import { fileURLToPath } from 'node:url'
import path from 'node:path'

const here = path.dirname(fileURLToPath(import.meta.url))
const root = path.resolve(here, '../..')

// Folder names may contain characters that mean something in a pattern.
const exact = (folder) => folder.replace(/[\\()[\]{}!*+?@|$^]/g, '\\$&')

export default function oba(options = {}) {
  return [svelte({ dynamicCompileOptions, ...options.svelte }), settings()]
}

// The styles of an email go into the email itself, because it can't load a file.
const mails = path.join(root, 'mail') + path.sep
const dynamicCompileOptions = ({ filename }) => (path.resolve(filename).startsWith(mails) ? { css: 'injected' } : undefined)

function settings() {
  return {
    name: 'oba',

    config(_config, { command, isSsrBuild }) {
      const port = Number(process.env.OBA_VITE_PORT ?? 5173)
      return {
        root,
        base: command === 'build' ? '/build/' : '/',
        publicDir: false, // Ruby serves public/
        resolve: {
          alias: [
            { find: '$oba/types', replacement: path.join(root, 'web/oba.gen.ts') },
            { find: '$oba', replacement: path.join(here, 'index.ts') },
          ],
        },
        build: isSsrBuild
          ? { outDir: 'ssr', emptyOutDir: true, rollupOptions: { input: path.join(here, 'server.ts') } }
          : { outDir: 'public/build', emptyOutDir: true, manifest: true, rollupOptions: { input: path.join(here, 'client.ts') } },
        // Everything goes into one bundle, so production needs Node but no node_modules.
        ssr: { noExternal: true },
        server: {
          host: '127.0.0.1',
          port,
          strictPort: true,
          origin: `http://127.0.0.1:${port}`,
          // The browser loads files from here, but it should never see the app's code or data.
          fs: { deny: ['.env', '.env.*', '*.{crt,pem}', '*.rb', `${exact(root)}/data/**`, `${exact(root)}/tmp/**`] },
        },
      }
    },

    // In development, Ruby asks Vite for the HTML of a page.
    configureServer(server) {
      server.middlewares.use('/__oba_ssr', async (request, response) => {
        const send = (status, data) => {
          response.writeHead(status, { 'content-type': 'application/json' })
          response.end(JSON.stringify(data))
        }
        try {
          let body = ''
          for await (const part of request) body += part
          const { render } = await server.ssrLoadModule(path.join(here, 'ssr.ts'))
          send(200, await render(JSON.parse(body)))
        } catch (error) {
          server.ssrFixStacktrace(error)
          send(500, { error: error.message, stack: error.stack })
        }
      })
    },
  }
}
