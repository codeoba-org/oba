// The small Node server that renders pages in production. Only Ruby talks to it, on this computer.
import { createServer } from 'node:http'
import { render } from './ssr'

const port = Number(process.env.OBA_SSR_PORT ?? 13714)

const server = createServer(async (request, response) => {
  const send = (status: number, data: unknown) => {
    response.writeHead(status, { 'content-type': 'application/json' })
    response.end(JSON.stringify(data))
  }
  if (request.method === 'GET') return send(200, { ok: true })
  try {
    let body = ''
    for await (const part of request) body += part
    send(200, await render(JSON.parse(body)))
  } catch (error) {
    const { message, stack } = error as Error
    send(500, { error: message, stack })
  }
})

server.listen(port, '127.0.0.1')
for (const signal of ['SIGTERM', 'SIGINT'] as const) process.on(signal, () => process.exit(0))
