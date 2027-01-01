# MCP servers

With an MCP server, people can use your app from a program with an AI, such as Claude Code or Cursor: "add a note to buy milk".
[MCP](https://modelcontextprotocol.io) is the protocol that these programs speak.

```
oba add mcp       # an example: list and add notes
bundle add mcp    # the official gem
oba migrate       # tables for the login
```

## The server

It is one file in `api/`. Its address is the folder, `/api/mcp`:

```ruby
# api/mcp/post.rb
kind :mcp
oauth true
access :user
limit 120, per: 60, by: :user

about "Reads and adds the user's notes."

tools do
  [ListNotes.new(current_user), AddNote.new(current_user)]
end
```

`about` tells the AI what the server is for. `tools` returns what it may use. You can have several servers, each in its own folder.

## The tools

A tool is a class in `ai/`. It is the same kind that your own [AI chats](ai.md#tools) use, so one class can serve both:

```ruby
# ai/add_note.rb
class AddNote < Oba::AI::Tool
  about "Saves a new note for the user."

  input do
    string :text, required: true, max: 500
  end

  def initialize(user)
    @user = user
  end

  def call = { id: @user.notes.create!(text: input.text).id }
end
```

- The AI chooses a tool by its name, here `add_note`, and its `about` line. Fields can have one too: `string :text, about: "..."`.
- `call` returns a text, or anything that can be JSON.
- Wrong input never reaches `call`. The AI gets the message and can try again. The same is true for a rule in your model.
- Other errors go to your log. The AI only hears that the tool did not work.

To add a tool, write the class and put it in the list.

## Connect a program

A program needs only the address. For example Claude Code:

```
claude mcp add --transport http my-app http://localhost:3000/api/mcp
```

Then type `/mcp` in Claude Code. It opens the browser, where you log in and allow it. Online, use your site's address. Your users do the same.

The line `oauth true` turns this on. OAuth is the protocol behind it, and oba does all of it:

| Address | What happens there |
|---|---|
| `/oauth/authorize` | asks the user whether the program may connect. People who are not logged in go to your login page first |
| `/oauth/programs` | shows the user's connected programs, with a button to disconnect each one |
| `/api/oauth/...`, `/.well-known/oauth-...` | used by the programs |

- **Link to `/oauth/programs`** from your account page: `<a href="/oauth/programs">Connected programs</a>`. Use `<a>` and not `Link`, because
  the page isn't made with Svelte.
- **A program can use only this server**, and only as the user who allowed it. Nothing else in `api/` accepts its token.
- **A connection ends** when the user disconnects it, or when the program is not used for 30 days. `Oba::Auth.end_api_tokens(user)` ends all of them.
- **Any program may ask.** The user decides, so the page shows where the program sends them.
- **`SITE_URL` must be the address that people use.** Programs refuse a server that calls itself something else.
- **An app without pages** gets a small login form for this, with email and password.
- The texts are in [your language files](languages.md), under `oba.oauth`.

`oba add mcp` writes the migration for two tables. If you have an older server, add the line and this file:

```ruby
# migrations/20260101000011_create_oauth_tables.rb
# Programs that users have connected to an MCP server by logging in. Deleting a grant ends all its tokens.
create_table :oauth_grants do |t|
  t.belongs_to :user, null: false, foreign_key: { on_delete: :cascade }
  t.text :client_id, null: false
  t.string :name, null: false
  t.string :path, null: false
  t.datetime :created_at, null: false
  t.datetime :last_used_at
end

# Only a hash of each token is stored.
create_table :oauth_tokens do |t|
  t.string :token_hash, null: false, index: { unique: true }
  t.belongs_to :grant, null: false, foreign_key: { to_table: :oauth_grants, on_delete: :cascade }
  t.string :kind, null: false
  t.text :redirect_uri
  t.string :challenge
  t.datetime :expires_at, null: false
  t.datetime :used_at
end
```

### With a token

Scripts can't open a browser. They send an [API token](login.md#api-tokens) instead, with or without `oauth true`. Make one in `oba console`:

```ruby
Oba::Auth.create_api_token(User.find_by(email: "you@example.com"), name: "MCP")
```

```
claude mcp add --transport http my-app http://localhost:3000/api/mcp --header "Authorization: Bearer TOKEN"
```

## Who can do what

The server follows the rules of every file in `api/`: without an `access` line it needs a login or a token, and
`current_user` is its owner.

- **Give every tool the current user**, and start at the user: `@user.notes`, never `Note`.
- **Be careful with tools that delete, pay or send.** A text that the AI reads can contain instructions, and the AI may follow them.
- **Set a `limit`.** An AI can call a tool many times in a minute.
- **`access :public`** is for tools that show what everybody may see. `current_user` is then `nil`. Such a server only
  answers at the address in `SITE_URL`.

## Tests

`call_tool` calls a tool like a program does, and returns the text that the AI gets:

```ruby
# test/mcp_test.rb
require_relative "test_helper"

class MCPTest < Oba::Test
  def test_a_note_is_added
    user = create_user
    use_api_token user
    call_tool "/api/mcp", "add_note", text: "Buy milk"
    assert_equal ["Buy milk"], user.notes.pluck(:text)
  end
end
```

`json[:result][:isError]` is true if the tool refused.

## What is not there

oba's servers offer tools, which is what most programs use. They don't offer MCP's prompts and resources, and a tool can't
send its answer in pieces. For those, use the gem directly and [mount](api.md#another-rack-app) it.
