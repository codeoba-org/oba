# Testing and debugging

```
oba test                        # all tests
oba test test/notes_test.rb
oba test --ssr                  # also draws every page and email with Node, like online
```

```ruby
# test/feedback_test.rb
require_relative "test_helper"

class FeedbackTest < Oba::Test
  def test_feedback_needs_a_text
    login create_user
    post "/feedback", { text: "" }
    assert_invalid :text
  end
end
```

Each test starts with an empty database, and its changes are undone at the end.

| Helper | Does |
|---|---|
| `create_user(email:, password:, role:)` | makes a user with a confirmed email. All of it is optional |
| `login user`, `logout` | the next requests are from this user, or from nobody |
| `get`, `post`, `put`, `patch`, `delete` | sends a request |
| `visit "/"` | loads the full HTML, like a first visit |
| `upload("photo.png", "image/png")` | a file for a form |
| `use_api_token user`, `use_token text` | sends a new token of this user, or this token, with every request |
| `follow_redirect` | opens the page of the last redirect |
| `props`, `flash`, `json`, `response` | what came back |
| `emails` | sent emails: `emails.last.to`, `.subject`, `.props[:link]`. With `--ssr` also `.html` |
| `jobs`, `run_jobs` | waiting jobs; runs them |
| `ai_answers "Hello"` | what the [AI](ai.md) will say |
| `call_tool "/api/mcp", "add_note", text: "Hi"` | what a tool of an [MCP server](mcp.md) answers |
| `assert_status 404`, `assert_redirect "/login"`, `assert_invalid :text` | checks the last answer |

With Postgres, tests use their own database, `myapp_test`. Set `TEST_DATABASE_URL` for another one.

## Find mistakes early

`oba check` loads every file and finds words it doesn't know, two files for one URL, missing Svelte files, waiting
migrations, unsafe SQL and type errors. It also runs [RuboCop](https://docs.rubocop.org), which finds likely mistakes in
Ruby, such as a variable that is never used. Its opinions about style are off: change that in `.rubocop.yml`.

Run it with the tests before you go online:

```
oba check && oba test --ssr
```

It can't know if `load` returns the right props. Only a test that opens the page can.

## The debug page

<http://localhost:3000/_oba> lists the last requests with their queries, times, props, emails and errors.
Its [API tab](api.md#try-your-api-in-the-browser) calls your API as any user.
It doesn't exist online, and on your computer it only opens at `localhost`, not from a phone or through a tunnel.

To stop inside your code, write `binding.irb`. The terminal with `oba dev` becomes a Ruby prompt at that line.

`oba console` opens Ruby with your app loaded.

## The log

```ruby
Oba.log.info("exported", user: current_user.id, count: 12)
```

Online, each line is JSON. The lines about a request and about an error in it have a `request_id`, which is also in the
`x-request-id` header of the answer. Your own lines don't have it. Add `request_id: request.id` if you need it.
Never log passwords or tokens.
