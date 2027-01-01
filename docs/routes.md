# Routes and access

## Folders are URLs

| File | Answers |
|---|---|
| `web/page.rb` | `GET /` |
| `web/notes/page.rb` | `GET /notes` |
| `web/notes/post.rb` | `POST /notes` |
| `web/notes/_id/page.rb` | `GET /notes/:id` |
| `web/notes/_id/delete.rb` | `DELETE /notes/:id` |
| `api/notes/get.rb` | `GET /api/notes` |

- `_id` matches one part of the URL. Read it as `params.id`.
- A fixed folder wins over a changing one: `/notes/new` uses `new/`, even beside `_id/`.
- `sign_in/` becomes `/sign-in`.
- Two files for the same URL stop the app at startup and name both files.

`oba routes` shows every URL, its file and who can open it.

## What is in a file

A file has no class around it. It starts with who may open it, and ends with what happens:

```ruby
# web/notes/_id/delete.rb
access :user

run do
  current_user.notes.find(params.id).destroy!
  redirect "/notes", notice: "Note deleted"
end
```

| File | For | You write |
|---|---|---|
| `page.rb` | showing a Svelte page | [`show`](pages.md#show) and `load` |
| `post.rb`, `put.rb`, `patch.rb`, `delete.rb` | handling a [form](forms.md) | `input` and `run`, which ends with a redirect |
| the same names in `api/`, and `get.rb` | answering [other programs](api.md) | `input`, `show` and `run`, which returns the data |
| `get.rb` in `web/` | downloads | `run`, which returns the whole response |

For anything else, name the kind in the first line:

| Line | For |
|---|---|
| `kind :raw` | [webhooks](api.md#full-control) |
| `kind :stream` | answers in pieces, such as from an [AI](ai.md) |
| `kind :live`, `kind :socket` | [live updates](live.md) |
| `kind :mcp` | [tools](mcp.md) for programs such as Claude Code |
| `kind :payment_webhook` | [payments](payments.md) |

You can add your own methods with `def`, below the block that uses them. They belong to this file only.

## Who can open it

Without an `access` line, everything in `web/` needs a login and everything in `api/` needs a token.
If you forget the line, visitors see the login page and no data leaks.

| Line | Who can open it |
|---|---|
| *(none)* or `access :user` | logged-in users |
| `access :public` | everyone |
| `access :guest` | only visitors who are not logged in, for login and signup pages |
| `access :verified` | users who confirmed their email |
| `access :recent` | users who logged in, or typed their password again, in the last 15 minutes |
| `access role: "admin"` | users with this role, or one of a list |
| `access plan: :pro` | customers on this [plan](payments.md) |

The line isn't inherited, so every file shows its own rule.

Pages send people on to where they can continue, such as the login or pricing page, and answer 403 for a wrong role. The API
answers 401 without a token, and 403 for everything else. A token has no recent login, so `:recent` lets every token in.

It decides who can open the URL. It can't know who owns a record, so start searches at the user:

```ruby
current_user.notes.find(params.id)   # good
Note.find(params.id)                 # shows anyone's note
```

## Parts of the URL

```ruby
params do
  date :day          # /calendar/tomorrow answers 404
end

query do
  string :sort, default: "new", in: %w[new old]
end
```

Read them as `params.day` and `query.sort`. Wrong values answer 404. Without a `params` block, every part is text,
which is fine for `find`. All field types are in [Forms](forms.md#fields).

## Rate limits

```ruby
limit 5, per: 60, by: :ip       # 5 times in 60 seconds
limit 5, per: 300, by: :email   # by the value of an input field
limit 100, per: 3600, by: :user
```

A form shows the message as `errors.form`. Everything else answers 429. Limits are off in tests, unless the
test sets `Oba::RateLimit.on_in_tests = true`.

## Helpers in every file

| Helper | Does |
|---|---|
| `current_user` | the logged-in user, or `nil` |
| `redirect "/notes", notice: "Saved"` | stops here and goes to a page on this site. Not in `api/` |
| `redirect url, away: true` | goes to another site |
| `not_found`, `forbidden` | stops with 404 or 403 |
| `session`, `request` | the visitor's session and the Rack request |
| `header "name", "value"` | adds a header to the answer |
| `paginate(notes, per: 20)` | splits a [long list](database.md#long-lists) into pages |
| `transaction do ... end` | saves [everything or nothing](database.md#several-changes-at-once) |
| `send_mail "welcome", to: ...` | sends an [email](jobs-and-email.md#email) |
| `sql("SELECT ...", value)` | your [own SQL](database.md#safe-sql) |
| `url("/notes")`, `site` | the full address of a page; the site's `name`, `description` and `url` |
| `t("key")` | a [translated](languages.md) text |

`find` and `find_by!` answer 404 when nothing is found.
