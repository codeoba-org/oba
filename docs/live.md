# Live updates

## From the server to the browser

Use this for notifications, progress and lists that update themselves.

```ruby
# web/notes/live/get.rb
kind :live

listen do
  "notes:#{current_user.id}"
end
```

`listen` returns the channel to listen to, or a list of channels. Send from anywhere, also from a job:

```ruby
Oba::Live.publish("notes:#{user.id}", { id: note.id, text: note.text })
```

```svelte
<!-- web/feed/page.svelte -->
<script lang="ts">
  import { onMount } from 'svelte'
  import { live } from '$oba'

  let messages = $state<string[]>([])

  onMount(() => live('/notes/live', (note) => messages.push(note.text)))
</script>

{#each messages as message, i (i)}<p>{message}</p>{/each}
```

`onMount` closes the connection when the visitor leaves the page.

- Put the user's id in the channel and take it from `current_user`, never from the browser.
- Inside a transaction, messages wait until the data is saved.
- **A browser that was offline misses messages.** Keep the truth in the database, and use messages to add to it or
  to say "load again": `live('/notes/live', () => router.reload())`.
- Access is checked again whenever the browser connects, at least every 30 minutes. A user who logs out
  elsewhere can receive messages until then.

## In both directions

For chats, games and shared editing. It needs one more gem: `bundle add websocket-driver`.

```ruby
# web/rooms/_id/socket/get.rb
kind :socket

listen do
  "room:#{params.id}"
end

receive do |data|
  text = data["text"].to_s[0, 500]
  publish "room:#{params.id}", { from: current_user.id, text: }
end
```

```svelte
<!-- web/rooms/_id/page.svelte -->
<script lang="ts">
  import { onMount } from 'svelte'
  import { getUrl, socket } from '$oba'

  type Message = { from: number; text: string }
  let messages = $state<Message[]>([])
  let text = $state('')
  let room: ReturnType<typeof socket>

  onMount(() => {
    room = socket<Message>(`${getUrl()}/socket`, (message) => messages.push(message))
    return () => room.close()
  })

  function send(event: SubmitEvent) {
    event.preventDefault()
    room.send({ text })
    text = ''
  }
</script>

{#each messages as message, i (i)}<p>{message.from}: {message.text}</p>{/each}
<form onsubmit={send}><input bind:value={text} aria-label="Message" /> <button>Send</button></form>
```

- In this example every user can enter every room. In a real app, check in `listen` that the user belongs to it,
  and use `not_found` if not.
- `receive` gets what the browser sent. **It isn't checked**, so check it yourself.
- `send_message(data)` answers only this browser. `publish` reaches everyone in the channel.
- Messages are JSON, up to 64 KB. The browser reconnects by itself, waiting longer each time.

## Several servers

Messages pass through the database, about a quarter of a second behind. With `REDIS_URL` they arrive at once.
Open connections don't use the web server's threads: in a test, one process held 1500 of them while other pages stayed fast.

Proxies must not hold back or cut these connections. oba sends the header that nginx needs, and a sign of life
every 15 seconds.
