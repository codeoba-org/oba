# AI

oba talks to Claude and OpenAI through their official gems, with the same code for both.

```
oba add ai              # an example: ask questions about your notes
bundle add anthropic    # Claude
bundle add openai       # OpenAI
```

In an [API app](api.md#an-app-with-only-an-api) the example is `POST /api/ask` instead of a page.

**Claude.** On your computer, sign in with `ant auth login` (from Anthropic's CLI), or put `ANTHROPIC_API_KEY` in `.env`.
Online, set `ANTHROPIC_API_KEY`. **OpenAI.** Set `OPENAI_API_KEY`.

## Ask

```ruby
chat = Oba::AI.claude("claude-opus-5-5", system: "Answer in one sentence.")
answer = chat.ask("Why is the sky blue?")

answer.text
answer.finish      # :complete, :cut_off, :refused or :too_many_tools
answer.usage       # { input:, cached:, output: }, in tokens, which cost money
```

Check `finish` before you use the text. Models can refuse, and long answers can be cut off at `max_tokens`, 16,000 by default.
`Oba::AI.openai(model, ...)` works the same. Other options go to the provider unchanged.

## Show the answer while it is written

```ruby
# in web/ask/answer/post.rb
kind :stream
limit 30, per: 3600, by: :user

input do
  string :question, required: true, max: 2000
end

run do
  chat = Oba::AI.claude("claude-opus-5-5")

  event_stream do |send|
    answer = chat.ask(input.question) { |text| send.({ text: }) }
    send.({ finish: answer.finish })
  end
end
```

```ts
import { stream } from '$oba'

let answer = $state('')
const end = await stream('/ask/answer', { question }, (text) => (answer += text))
if (end.finish !== 'complete') answer += ' (not finished)'
```

`stream` throws if the connection breaks. Pass `{ signal }` to stop it; the call to the provider then stops too.
`web/ask` in the example has the complete page.

**Always set a `limit`**, because every answer costs money. A stream keeps one thread busy, so oba
runs at most `OBA_THREADS - 2` at once in each process and answers 503 to others. Raise `OBA_THREADS` if you need more.

## Typed data

```ruby
fields = Oba::Fields.new do
  string :title, about: "At most five words"
  string :mood, in: %w[happy sad neutral]
  list :tags, of: :string
end

answer = chat.ask("Describe this note: #{note.text}", output: fields)
answer.data.title if answer.data     # nil if the answer didn't fit
```

## Tools

A tool lets the model look things up, up to 5 times per question (`tool_rounds:`). It is a class in `ai/`:

```ruby
# ai/count_notes.rb
class CountNotes < Oba::AI::Tool
  about "Counts the user's notes that contain a word"

  input do
    string :word, required: true, max: 100
  end

  def initialize(user)
    @user = user
  end

  def call = { count: @user.notes.containing(input.word).count }
end
```

```ruby
chat = Oba::AI.claude("claude-opus-5-5", tools: [CountNotes.new(current_user)])
```

Text from visitors, notes or web pages can contain instructions that the model may follow. So give a tool the current
user, let it reach only what that user may see, and be careful with tools that change or send something.

To let other programs use your tools, such as Claude Code, offer them in an [MCP server](mcp.md).

## Continue later

```ruby
saved = JSON.generate(chat.history)
chat = Oba::AI.claude("claude-opus-5-5", history: JSON.parse(saved))
```

You can continue with the other provider. It gets the text, but not the tool calls.

## Fallback

The example sends `fallbacks: "default"`: if Claude's safety checks decline a question by mistake, another Claude model
may answer. Delete the two lines in `web/ask/answer/post.rb` to turn it off.

## Tests

Tests never call a provider. Say what the AI will answer:

```ruby
ai_answers "Hello", { title: "Milk", mood: "happy", tags: [] }
```

`Oba::AI::Fake.asked` holds what your code sent.
