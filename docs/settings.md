# Settings

`app.rb` holds what is the same everywhere. Environment variables hold what is secret or differs between places.

## app.rb

| Line | Does |
|---|---|
| `describe name:, description:, locale:` | the site's name, description and language |
| `login :password, :magic_link, :google, :github` | how people [log in](login.md) |
| `schedule "every day at 03:00 UTC", CleanUp` | runs a [job](jobs-and-email.md#schedules) |
| `admin at: "/admin" do ... end` | the [admin panel](admin-and-backups.md) |
| `payments :stripe, plans: { pro: "price_123" }` | [who takes the money, and the plans](payments.md) |
| `search_engines true` | lets [search engines](seo.md) in |
| `trust_proxies "10.0.0.0/8"` | believes these proxies about the visitor's address |
| `mount "/path", RackApp` | adds another Rack app |
| `ssr false` | draws pages only in the browser. Emails still need Node |

Your own settings:

```ruby
settings do
  string :weather_key, required: true    # reads WEATHER_KEY
  integer :max_notes, default: 100
end

Oba.settings.weather_key
```

If one is missing or wrong, the app doesn't start and names all of them. Values are never printed.

## Environment variables

On your computer, `.env` is read too. Don't commit it.

| Variable | For |
|---|---|
| `SITE_URL` | the public address, such as `https://example.com`. Used in emails and previews |
| `SECRET_KEY` | at least 64 characters. Changing it logs everybody out |
| `DATABASE_URL` | see [Database](database.md) |
| `SMTP_URL`, `MAIL_FROM` | see [Email](jobs-and-email.md#email) |
| `STORAGE_URL`, `BACKUP_URL` | see [Files](files.md) and [Backups](admin-and-backups.md#backups) |
| `REDIS_URL` | shares the cache, limits and live messages between servers. Needs `bundle add redis` |
| `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` | see [Google, GitHub and others](login.md#google-github-and-others). Each service has its own two |
| `STRIPE_SECRET_KEY`, `STRIPE_WEBHOOK_SECRET` | see [Stripe](payments.md#stripe) |
| `POLAR_ACCESS_TOKEN`, `POLAR_WEBHOOK_SECRET`, `POLAR_SERVER` | see [Polar](payments.md#polar) |
| `ANTHROPIC_API_KEY`, `OPENAI_API_KEY` | see [AI](ai.md) |
| `PORT` | the port of `oba start`, 3000 by default |
| `OBA_THREADS` | requests at the same time in each web process, 5 by default |
| `OBA_WORKERS` | web processes. 0 means one process, which is the default |
| `OBA_JOB_THREADS` | jobs at the same time, 5 by default |
| `OBA_STOP_TIMEOUT` | seconds that jobs get to finish when the app stops, 25 by default |

## Middleware

The list in `app.rb` runs from top to bottom for each request. Any Rack middleware can be added.

| Middleware | Does |
|---|---|
| `RequestID` | gives each request an id for the log |
| `SecureHeaders` | tells browsers to be strict |
| `Static` | sends files from `public/` |
| `Log` | writes one line per request |
| `Locale` | picks the language |
| `Session` | reads the encrypted cookie |
| `Errors` | turns errors into pages |
| `CrossOrigin` | refuses forms from other sites |
| `MaxBody` | refuses large requests, 1 MB by default |
| `CORS` | lets named sites use the [API](api.md). Not in the list by default |

Browsers may only load scripts from your own site. If you need another source, change the line of `SecureHeaders`:

```ruby
use Oba::Middleware::SecureHeaders, policy: { "script-src" => "https://js.example.com" }
```

### Write your own

Middleware runs for every request. For one page, use `access`, `limit` or a method in the route file instead.

This one closes the site while a file called `tmp/maintenance` exists:

```ruby
# lib/maintenance.rb
class Maintenance
  def initialize(app, message: "Back soon")
    @app = app
    @message = message
  end

  def call(env)
    return @app.call(env) unless File.exist?(Oba.app!.path("tmp/maintenance"))
    [503, { "content-type" => "text/plain", "retry-after" => "600" }, [@message]]
  end
end
```

Load it in `app.rb`, and put it where it should run:

```ruby
require "oba"
require_relative "lib/maintenance"

Oba.app do
  middleware do
    use Oba::Middleware::RequestID
    use Maintenance, message: "We are moving the tents"
    # ... the rest of the list
  end
end
```

- `@app.call(env)` runs the rest of the list and then the page. Return your own `[status, headers, body]` to stop there.
- `Oba::Request.new(env)` reads the request. `user` and `session` only work below `Session`.
- An error becomes an error page only below `Errors`.
- `oba dev` doesn't watch `lib/`. Press `r` after a change.

## Behind a proxy

With Cloudflare or nginx in front, set `trust_proxies`. Otherwise every visitor seems to have the proxy's address,
and they all share one rate limit. Name only your own proxies: anyone else could lie about the address.
