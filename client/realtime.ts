// Live updates, WebSockets and streamed AI answers. Use them in onMount or in event handlers.

/** Listens to an Oba::LiveStream. The browser reconnects by itself. Returns a function that stops it. */
export function live<Message = any>(url: string, onMessage: (message: Message) => void) {
  const source = new EventSource(url)
  source.onmessage = (event) => onMessage(JSON.parse(event.data))
  return () => source.close()
}

/** Opens an Oba::WebSocket and reconnects when the connection is lost. */
export function socket<Message = any>(url: string, onMessage: (message: Message) => void) {
  let connection: WebSocket
  let closed = false
  let attempts = 0
  let timer: ReturnType<typeof setTimeout>
  const waiting: string[] = []

  const connect = () => {
    connection = new WebSocket(new URL(url, location.href.replace(/^http/, 'ws')))
    connection.onopen = () => {
      attempts = 0
      waiting.splice(0).forEach((text) => connection.send(text))
    }
    connection.onmessage = (event) => onMessage(JSON.parse(event.data))
    connection.onclose = () => {
      if (closed) return
      // Waits longer each time, with some chance, so a restarted server isn't flooded.
      timer = setTimeout(connect, Math.min(30_000, 500 * 2 ** attempts++) * (0.5 + Math.random() / 2))
    }
  }
  connect()

  return {
    send(message: unknown) {
      const text = JSON.stringify(message)
      if (connection.readyState === WebSocket.OPEN) connection.send(text)
      else if (waiting.length < 100) waiting.push(text)
    },
    close() {
      closed = true
      clearTimeout(timer)
      connection.close()
    },
  }
}

/**
 * Posts to a streaming endpoint and calls `onText` for each piece of the answer.
 * Resolves with the last message, which holds the finish reason. Pass a signal to stop it.
 */
export async function stream(
  url: string,
  data: unknown,
  onText: (text: string) => void,
  options: { signal?: AbortSignal } = {},
): Promise<{ finish: string; [key: string]: unknown }> {
  const response = await fetch(url, {
    method: 'POST',
    headers: { 'content-type': 'application/json', accept: 'text/event-stream' },
    body: JSON.stringify(data),
    signal: options.signal,
  })
  if (!response.ok || !response.body || !response.headers.get('content-type')?.includes('event-stream')) {
    throw new Error(`The answer could not be loaded (${response.status}).`)
  }
  const reader = response.body.pipeThrough(new TextDecoderStream()).getReader()
  let text = ''
  while (true) {
    const { value, done } = await reader.read()
    if (done) throw new Error('The connection was lost before the answer was complete.')
    text += value
    const events = text.split('\n\n')
    text = events.pop()!
    for (const event of events) {
      const line = event.split('\n').find((part) => part.startsWith('data: '))
      if (!line) continue
      const message = JSON.parse(line.slice(6))
      if (message.text) onText(message.text)
      if (message.error) throw new Error(message.error)
      if (message.finish) return message
    }
  }
}
