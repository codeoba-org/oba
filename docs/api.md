# API and webhooks

## An app with only an API

```
oba new shop --api
```

This makes an app without pages, for a mobile app or a website that is made with something else. Its emails are
Svelte files, like in a website, so it needs Node.
It has:

| Address | Does |
|---|---|
| `POST /api/signup`, `POST /api/login` | answer with a token |
| `POST /api/logout` | ends the token |
| `GET /api/me` | the user of the token |
| `POST /api/verify` | verifies the email with the code from the email |
| `POST /api/password/forgot`, `POST /api/password/reset` | a new password, with a code from an email |
| `/api/notes` | an example that lists, creates, changes and deletes |
| `/admin` | the [admin panel](admin-and-backups.md), with its own login page |

The `README.md` of the new app shows how to try it with `curl`. Tokens end after 90 days: change this in
`models/user.rb`. The [emails](jobs-and-email.md) are in `mail/`.

`oba add` works here too, with files that fit an API:

| Command | Writes |
|---|---|
| `oba add stripe` or `polar` | `/api/billing`, checkout, portal and the webhook, see [payments](payments.md#in-an-app-with-only-an-api) |
| `oba add ai` | `POST /api/ask`, a stream of text, see [AI](ai.md) |
| `oba add mcp` | `/api/mcp`, an [MCP server](mcp.md) |
| `oba add mail invoice` | a Svelte email |

Only `oba add page` doesn't, because an API has no pages.

## Try your API in the browser

While `oba dev` runs, <http://localhost:3000/_oba/api> lists your API. Choose an address, choose a user, change the
example and press Send. You see the answer, its database queries, and the same call for `curl`.

- The call is real: it changes your development database, and access rules and limits count as usual.
- You need no token. oba makes one for the call and deletes it afterwards.
- Files, live updates, WebSockets and MCP servers can't be tried there.

## In a website

Your own Svelte pages don't need an API: pages and forms already talk to Ruby. `api/` is for other
programs, such as a mobile app.

### JSON

```ruby
# api/notes/get.rb
show notes: [:id, :text, :created_at]

run do
  { notes: current_user.notes.order(id: :desc).limit(100) }
end
```

```ruby
# api/notes/post.rb
status 201
limit 60, per: 60, by: :user

input do
  string :text, required: true, max: 500
end

show id: :integer

run do
  current_user.notes.create!(text: input.text)
end
```

```
curl https://your-site.com/api/notes -H "Authorization: Bearer oba_..."
```

- Callers need a [token](login.md#api-tokens). Cookies don't work here.
- Only what the [`show`](pages.md#show) line lists is sent. Without it, the answer is an empty 204.
- Wrong input answers 422: `{ "error": "...", "fields": { "text": "Text is required" } }`.

To let another website call the API from the browser, add this at the top of the middleware list in `app.rb`:

```ruby
use Oba::Middleware::CORS, "https://app.example.com"
```

## Full control

A `get.rb` in `web/` returns the response itself. A download:

```ruby
# web/notes/export/get.rb
run do
  lines = current_user.notes.order(:id).pluck(:text)
  download lines.join("\n"), name: "notes.txt", type: "text/plain"
end
```

A webhook from another service. `kind :raw` says that this isn't a form. The signature is the login, so compare it
safely:

```ruby
# web/hooks/shop/post.rb
kind :raw
access :public

run do
  body = request.body.read
  expected = OpenSSL::HMAC.hexdigest("SHA256", ENV.fetch("SHOP_SECRET"), body)
  forbidden unless Rack::Utils.secure_compare(expected, request.get_header("HTTP_X_SIGNATURE").to_s)

  Oba.log.info("shop", event: JSON.parse(body)["event"])
  text "ok"
end
```

oba blocks form posts that browsers send from other sites. Webhooks don't come from browsers, so they pass.

## Another Rack app

```ruby
mount "/queue", SomeRackApp   # in app.rb
```

oba can't check who opens it. Protect it yourself.
