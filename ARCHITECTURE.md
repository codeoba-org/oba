# oba architecture

Status: everything in this document is built. Two steps of the build order are still open: a real
product online (step 14), and the one-day test with a person who doesn't know oba (step 15). How to
use oba is in `docs/`. This document says why it is the way it is.

oba is a full stack framework for Ruby and Svelte. Ruby owns routing, data and validation.
Svelte renders the pages, first on the server and then in the browser. It is built on Rack,
not on Rails.

## Philosophy

**Ship products fast, with code a human can understand.**

1. Easy for a human to learn, read and write.
2. Batteries included, so you ship fast.
3. Everything can be tested and observed.
4. You never have to search for a library.
5. One good answer for the database, login and the rest.
6. You can still maintain it years later.
7. The admin panel comes free.
8. The easy way is the safe way, and unsafe code looks unsafe.

The order matters: when two conflict, the higher one wins. A feature that saves time but
is hard to understand doesn't go in.

The test for number 1: someone who knows basic Ruby and Svelte can build a small app in one
day, using only the docs and no AI. If they can't, oba gets simpler.

## Technical principles

1. **Few conventions, all visible.** The folder is the URL. `oba routes` lists every URL,
   its file and who can open it.
2. **One short file per page or form, with no class around it.** Pages have `load`. Everything else has `run`.
3. **No callbacks.** There is no `before_action`. Access is one line at the top of the file.
4. **No changes to Ruby's own classes by oba.** Active Record does bring some, such as `present?`.
5. **Everything is Rack.** Any Rack middleware works with oba.
6. **oba writes what you read every day.** It uses proven gems for databases, passwords and
   protocols.

### Gem rule

A gem is allowed if it works without Rails and does one job. Many of these gems are also used
by Rails. Active Record is the one large gem: it brings in Active Support, and is worth it because
many Ruby developers already know it.

| Gem | For |
|---|---|
| `rack`, `rack-session` | requests, responses and session cookies |
| `puma` | web server |
| `zeitwerk` | loading models, jobs and AI tools by file name |
| `activerecord` | queries, models and the words used in migrations |
| `bcrypt` | password hashing |
| `mail` | building and sending email |
| `marcel` | detecting file types |
| `erubi` | HTML templates for admin and debug pages, with escaping on |
| `i18n` | translations |
| `fugit` | schedule and time zone calculations |
| `thor` | the `oba` command |
| `nio4r` | holding many open connections, also used by Puma |
| `concurrent-ruby` | thread-safe helpers, also used by `i18n` |
| `base64` | no longer part of Ruby itself |
| `minitest`, `rack-test` | tests |

The app's Gemfile adds a database gem, `sqlite3` or `pg`. Optional parts need one more gem:

| Part | Gem |
|---|---|
| `oba/payments/stripe` | `stripe` |
| `oba/ai` | `anthropic`, `openai` |
| `oba/mcp` | `mcp` |
| `oba/storage/s3` | `aws-sdk-s3`, for both S3 and R2 |
| `oba/redis` | `redis` |
| `oba/ws` | `websocket-driver` |

oba is one gem with one version. An optional part loads only when the app first uses it, and
names the missing gem if it isn't installed.

## App layout

```
myapp/
├── config.ru                 # starts the app
├── app.rb                    # settings and middleware, in order
├── web/
│   ├── shared.rb             # data every page needs
│   ├── sitemap.rb            # adds pages with dynamic URLs to the sitemap
│   ├── layout.svelte         # wraps every page
│   ├── error.svelte          # 404 and 500 pages
│   ├── page.svelte           # GET /
│   ├── page.rb               # its data and access
│   └── notes/
│       ├── page.svelte       # GET /notes
│       ├── page.rb
│       ├── post.rb           # POST /notes (form action)
│       └── _id/
│           ├── page.svelte   # GET /notes/:id
│           ├── page.rb
│           └── delete.rb     # DELETE /notes/:id
├── api/
│   └── notes/
│       ├── get.rb            # GET /api/notes
│       └── post.rb           # POST /api/notes
├── models/                   # database code, no HTTP
├── jobs/
├── mail/                     # one Svelte file per email, and their layout
├── ai/                       # tools that AI models may use
├── locales/
├── migrations/
├── test/
├── public/                   # served as is
│   ├── favicon.ico  icon.svg  apple-touch-icon.png
│   ├── og.png                # image shown when a link is shared
│   ├── site.webmanifest
│   ├── llms.txt
│   └── build/                # built JS and CSS
├── ssr/                      # built bundle Node uses to render pages
├── Gemfile
├── package.json
└── vite.config.ts
```

| File | Contains |
|---|---|
| `page.svelte` | the page component |
| `page.rb` | who can open it, what it shows, and `load` |
| `post.rb`, `put.rb`, `patch.rb`, `delete.rb` in `web/` | `input` and `run`, which handle a form |
| `get.rb`, `post.rb` and so on in `api/` | `input`, `show` and `run`, which answer with JSON |
| `layout.svelte` | wraps the pages in its folder and the folders below it |
| `error.svelte` | shown when a page is missing or fails |

Rules:

- `web` and `api` both use `models`. They never use each other.
- `models` know nothing about HTTP.

## Routes

The folder is the URL, and the file name is the HTTP method.

- **Dynamic parts** start with an underscore: `_id` matches one part of the URL, available
  as `params.id`.
- **Fixed folders win.** `/notes/new` uses `new/` even if `_id/` exists beside it.
- **Dashes:** a folder called `sign_in` becomes `/sign-in`.
- **No class names.** oba puts each file into its own class without a name, so there is nothing
  to keep in step with the path.
- **Conflicts** stop the app at startup with both file names. Two dynamic folders side by
  side, or `id/` beside `_id/`, are conflicts.
- **A page without `page.rb`** shows no data and requires login, like every other page.

oba builds the route table once at startup. In development, it rebuilds it when files change.

```
$ oba routes
GET     /                 web/page.rb              public
GET     /notes            web/notes/page.rb        user
POST    /notes            web/notes/post.rb        user
GET     /notes/:id        web/notes/_id/page.rb    user
GET     /api/notes        api/notes/get.rb         token
```

## Access

**Every route in `web/` requires login, and every route in `api/` requires a token, unless
its file says otherwise.** One line at the top of the file changes it:

| Line | Who can open it |
|---|---|
| *(none)* | logged-in users in `web/`, valid tokens in `api/` |
| `access :public` | everyone |
| `access :guest` | only logged-out users, for pages such as login |
| `access :verified` | users with a verified email |
| `access :recent` | users who logged in recently, for sensitive actions |
| `access role: :admin` | users with that role |

Forgetting the line gives a login page, not a data leak. The line isn't
inherited, so each file shows its own rule.

This decides who can open a route. It can't know who owns a record, so queries for private
data start from the user:

```ruby
current_user.notes.find(params.id)   # not Note.find(params.id)
```

## Handlers

### Page: show a Svelte component

```ruby
# web/notes/_id/page.rb
access :user

show note: [:id, :text]

load do
  { note: current_user.notes.find(params.id) }
end
```

```svelte
<!-- web/notes/_id/page.svelte -->
<script lang="ts">
  import type { PageProps } from '$oba/types'
  let { note }: PageProps<'notes/_id'> = $props()
</script>

<h1>{note.text}</h1>
```

Only the fields listed in `show` reach the browser. A model can be returned directly,
because oba reads the listed fields from it and ignores the rest. `note` means one `Note` and
`notes` means a list of them, and the types come from the database. For other values the type is
written out, such as `total: :integer`. A new database column
never leaks by accident.

A missing value or a wrong type is an error, in development, tests and production alike.

### Action: handle a form

```ruby
# web/notes/post.rb
access :user

input do
  string :text, required: true, max: 500
end

run do
  current_user.notes.create!(text: input.text)
  redirect "/notes", notice: "Note saved"
end
```

Invalid input never reaches `run`. The form gets its field errors automatically, also when a
model's own validation fails. For any other rule, `run` can stop with `invalid :text, "Already used"`.

### Several forms on one page

Each form posts to its own URL, so each has its own file. A folder can hold an action without
a page:

```
web/settings/
├── page.svelte               # GET /settings, shows all three forms
├── page.rb
├── profile/post.rb           # POST /settings/profile
├── password/post.rb          # POST /settings/password
└── avatar/post.rb            # POST /settings/avatar
```

- **After success,** the action redirects, usually back to `/settings`.
- **After invalid input,** oba redirects back to the page that sent the form, with the errors.
  It only accepts a page on the same site, and otherwise uses the nearest parent page.
- **Errors stay with their form.** oba's form helper names each form after its URL and uses
  that name as Inertia's error bag. An `email` error in one form never shows in another.
- **Other forms keep what the user typed**, because the page isn't reloaded.
- **Same form, many rows,** such as a delete button for each note, posts to `/notes/:id`. One
  file handles them all.
- **Two buttons in one form,** such as "Save draft" and "Publish", should be two actions if
  they do different things. If they differ only by a value, declare it as an input:
  `string :status, in: ["draft", "published"]`.

One action never checks which form was sent.

### JSON: an endpoint for outside clients

```ruby
# api/notes/get.rb
show notes: [:id, :text]

run do
  { notes: current_user.notes }
end
```

Svelte pages normally don't use `api/`. An app with no outside clients can leave it out.

### Full control

For file downloads, webhooks and streaming, a file can return the whole Rack response. Its first line
names the kind, such as `kind :raw`, `:stream`, `:live`, `:socket` or `:mcp`. A complete Rack app can also be mounted in `app.rb`. `oba routes` lists it
as `mounted`, because oba can't check its access rules.

### Fields

`params`, `query` and `input` use the same small set of types: `string`, `integer`, `float`,
`boolean`, `date`, `time`, `file`, `object` and `list`. Values in `show` are required unless the
database column can be empty or the type ends with `?`, as in `:string?`. Rules for input include `required`, `min`, `max`,
`format` and `in`.

Undeclared input is dropped. The handler never sees it.

### Errors

- URL values that can't be parsed return 404. Invalid API input returns 422 with field errors.
- `not_found` and Active Record's `RecordNotFound` return 404. `forbidden` returns 403.
- Any other error is logged and returned as a 500 with no details.
- Pages show errors with `error.svelte`, without the layout, because the layout may be what
  failed. If that fails too, oba sends plain text. The API
  returns errors as JSON.

### File uploads

```ruby
input do
  file :avatar, max_size: "5 MB", types: ["image/png", "image/jpeg"]
end
```

Large files go to a temporary file, not memory. oba detects the type from the content,
because the name and type sent by the browser can be faked. The route's body limit is raised
to fit its declared files.

## Layouts and shared data

A `layout.svelte` wraps every page in its folder and the folders below it. Layouts don't
load their own data. Data that every page needs comes from one file:

```ruby
# web/shared.rb
show email: :string?

load do
  { email: current_user&.email }
end
```

Any layout or page can read it, with a generated type. It runs for every page, so it should
stay small and fast. Flash messages such as `notice` are included automatically.

## Request flow

oba uses [Inertia](https://inertiajs.com) version 3 between Ruby and Svelte. We use its
official Svelte client, and write the server side ourselves, because the existing Ruby gem
depends on Rails. The Vite plugin and the Node program that renders pages are ours too: together
they are short, and they know oba's folders.

**First visit.** Ruby runs `load`, then asks Node for the page's HTML. The response contains
that HTML and the page data as escaped JSON. The browser hydrates it.

**Navigation.** The client requests the same URL with an `X-Inertia` header. Ruby runs the
same `load` and returns JSON, without using Node:

```json
{ "component": "notes/_id", "props": { "errors": {}, "note": {} }, "url": "/notes/5", "version": "a1b2c3" }
```

**Forms.** The client posts to an action, then follows the redirect. If the input is invalid,
oba redirects back to the form with the errors.

What the server side must do in v1:

- Send `Vary: X-Inertia`, so caches don't mix the HTML and JSON forms.
- Escape `<` in the page JSON, so user text can't end the script tag.
- Answer 409 with the new location if the browser has an old frontend, and keep flash
  messages for the reload.
- Redirect with 303 after actions.
- Keep form errors apart with the `X-Inertia-Error-Bag` header.
- Without JavaScript, HTML forms only send GET and POST. oba's form adds `?_method=delete` to the
  address, and errors come back with the next page. What was typed is lost in that case.
- Answer 409 with a location header for redirects to other sites, such as Stripe or Google.
- Support partial reloads, which refresh some of a page's props.

Inertia's deferred, merged, once and live props are not in v1.

## Server-side rendering

`oba start` runs Node beside Puma. Ruby sends it the page data over local HTTP and gets the
HTML back.

```
browser ──> Ruby ──> load ──> props
              │
              ├──> Node: page data  ──>  { head, body }
              │
browser <── Ruby: full HTML
```

Node does no routing, data loading or login checks.

- **Local only:** Node listens on `127.0.0.1`, so nobody outside the machine can reach it.
- **Titles and meta tags** use Svelte's `<svelte:head>`.
- **Failure:** if rendering fails or takes too long, oba logs it and sends the page without
  server HTML. The browser then renders it, so the site stays up. In tests it is an error.
- **Crashes:** `oba start` restarts Node if it exits.
- **Opting out:** an app can turn SSR off. It then needs no Node in production.

Two rules for page components:

- Browser APIs such as `window` can only be used in `onMount`, `$effect` or event handlers.
- Don't keep per-user data in module-level variables. All requests share the Node process, so
  that data could leak to another user.

## Search engines and link previews

`oba new` creates an app that is ready to be found and shared. It asks for the site's name,
description and public URL, and writes them into `app.rb`.

| File | Where it comes from |
|---|---|
| `favicon.ico`, `icon.svg`, `apple-touch-icon.png` | placeholders in `public/`, replace them |
| `og.png` | a 1200 × 630 placeholder in `public/`, replace it |
| `site.webmanifest` | written once with the site's name and icons |
| `llms.txt` | written once as a short description of the site for AI tools, edit it |
| `/robots.txt` | made by oba, because it contains the sitemap's full URL |
| `/sitemap.xml` | made by oba from the route table |

A file with the same name in `public/` replaces the one oba makes.

### Page tags

Each public page uses one component:

```svelte
<script lang="ts">
  import { Seo } from '$oba'
</script>

<Seo title={post.title} description={post.summary} image={post.cover_url} />
```

It writes the title, description, canonical URL, Open Graph tags and X (Twitter) card. Anything
left out uses the site's values from `app.rb`. The canonical URL has no query string unless the
page sets one. These tags depend on SSR, because many link preview tools don't run JavaScript.

### Sitemap

Pages with `access :public` and a fixed URL are listed automatically. oba can't guess dynamic
URLs, so the app adds them:

```ruby
# web/sitemap.rb
load do
  Post.published.each do |post|
    add "/posts/#{post.slug}", updated_at: post.updated_at
  end
end
```

A page can leave the sitemap and search results with `search false`.

### What stays out of search results

- **Private pages, guest pages and the API** get an `X-Robots-Tag: noindex` header.
- **Test and staging sites** get it on every page. Only an app with `search_engines true` in its
  production settings can be indexed.
- **`robots.txt` doesn't block those pages.** A crawler that is blocked can't see `noindex`. It
  also never lists private URLs, because anyone can read the file.
- None of this protects private data. The access rules do.

### Placeholders

`oba check --launch` lists what is left to do before going online: unchanged placeholder images,
an unedited `llms.txt`, a missing public URL, `search_engines` still off, and public pages without
a title or description. Development shows the same list on the debug page.

`llms.txt` is a proposal, not an established standard, and not every AI tool reads it. It costs
nothing to include, but don't rely on it for traffic.

## TypeScript types

oba reads the `show` lines and the database columns, and writes `web/oba.gen.ts` in development. The file
is committed. A renamed field then becomes a `svelte-check` error in the page that uses it.

## Catching mistakes without a compiler

Ruby finds many mistakes only when the code runs, so two things are in the core from stage 1.

**`oba check`** runs in CI and before each build. It:

- loads every file, which finds syntax errors, unknown words and columns, and route conflicts
- checks that every page has a `page.svelte`
- checks that `oba.gen.ts` is up to date, then runs `svelte-check`
- reports SQL built with string interpolation

**Test helpers** make each handler easy to test:

```ruby
class NotesTest < Oba::Test
  def test_user_cannot_open_another_users_note
    note = create_user.notes.create!(text: "private")
    login create_user
    get "/notes/#{note.id}"
    assert_status 404
  end
end
```

Each test runs in a database transaction that is rolled back. Emails and jobs are captured,
so tests can check them. `oba check` can't prove that `load` returns the right data; only a
test that opens the page can. `oba add page` therefore writes a test too.

## Processes

| | Development (`oba dev`) | Production (`oba start`) |
|---|---|---|
| Web | Puma, reloads changed files | Puma |
| JS and CSS | Vite dev server, with hot reload | files in `public/build` |
| SSR | Vite dev server | Node |
| Jobs | a thread beside Puma, so changed code reloads | job process |

`oba start` starts these processes, restarts any that crash and stops them cleanly. Jobs have
their own process because Ruby threads share one CPU core, so a heavy job would slow the site.

All of them run in one container by default. A larger app can run `oba start web` and
`oba start jobs` in separate containers.

### Live connections

An open SSE, WebSocket or AI stream can hold a Puma thread for as long as it lasts, and
there are only a few. SSE and WebSocket connections will therefore be taken over from Puma
(Rack's "hijack") and handled by one background thread. AI streams keep a thread each, with
a limit on how many run at once.

This was the riskiest part of the design, so it was measured. One Puma process held 1500 idle SSE
connections with 2 to 5 MB more memory. Other requests took 0.2 ms in the median, and one message
reached all 1500 browsers in 7 ms. So oba keeps Puma and doesn't need Falcon.

## What oba provides

### Foundation

| Part | Provides |
|---|---|
| Config | settings from environment variables |
| Database | connection, models and migrations through Active Record |
| Middleware | security headers, limits, logging |
| Sessions | sessions and flash messages |
| Auth | email and password, magic link, Google, GitHub and OpenID Connect login |
| Jobs | background jobs with retries, and scheduled jobs |
| Mail | SMTP email drawn by Svelte, a preview in development |
| Debug | a debug page in development, structured logs in production |

### Features

| Part | Provides |
|---|---|
| Pagination | page and cursor pagination, plus a Svelte component |
| Admin | list, search, create, edit and delete screens |
| Backups | scheduled database backups, cleanup and restore |
| Storage | files on local disk, S3 or Cloudflare R2 |
| Cache | get, set, expiry and "load once" |
| Live | server-to-browser updates over SSE |
| WebSockets | two-way connections |
| Translations | shared by Ruby and Svelte |
| Payments | checkout, customer portal, subscriptions and webhooks, with Stripe or Polar |
| AI | Claude and OpenAI: text, streaming, typed output and tools |
| MCP | tools from `ai/` for other programs |
| Redis | shared cache, live updates and rate limits for several servers |

**Config.** Settings are declared in `app.rb`. If any are missing or invalid, the app stops
at startup and lists all of them, without printing their values. In development, a `.env`
file is read too. `oba new` adds it to `.gitignore`.

**Database.** SQLite and Postgres, SQLite first. Active Record is used without the rest of Rails.

- A migration is a file with only the changes, such as `add_column :notes, :color, :string`. oba runs
  them itself, each in a transaction, and can undo the ones that Active Record knows how to reverse.
- SQLite uses WAL mode and a busy timeout, because the web and job processes both write.
- Models hold data rules and queries. Callbacks such as `after_create` work, but oba never uses
  them and the docs advise against them.

**Safe SQL.** Active Record builds queries from Ruby values. SQL written by hand is possible in
`where("...")` and `sql("...")`, with user input passed separately. Ruby can't stop someone from
putting user input inside that string, so `oba check` reports it. This is weaker than oba's first design, in Go,
where it didn't compile.

**Debug.** In development, a debug page lists recent requests with their SQL queries, timings,
props, sent emails, SSR time and errors. In production the page doesn't exist. Every log line
carries a request ID instead. Passwords, tokens and cookies are never recorded.

**Jobs.** Stored in the app's database, so there is no extra service to run.

```ruby
class SendWelcome < Oba::Job
  def call(user_id)
    user = User.find_by(id: user_id) or return
    send_mail "welcome", to: user.email, subject: "Welcome", email: user.email
  end
end

SendWelcome.later(user.id)
SendWelcome.in(10 * 60, user.id)   # seconds
```

- A job can be added in the same transaction as other data. If the transaction fails, the job
  is never created.
- Failed jobs retry with growing delays. After the last try they are kept as failed, and can
  be run again.
- A job can occasionally run twice, for example after a crash. Jobs must be written so that a
  second run does no harm.
- On shutdown, oba waits for running jobs for a limited time. Unfinished ones run again later.

**Scheduled jobs** are listed in `app.rb`, such as
`schedule "every day at 03:00 Europe/Istanbul", CleanUp`. Each run happens on only one server.
If the app was down at that time, the job runs once when it starts again.

**Mail.** Each email is a Svelte file in `mail/`, drawn by the same Node program as the pages. Only
the values passed to `send_mail` reach it, and a forgotten one is an error. The plain text version is
made from the HTML. SMTP works with nearly every provider. In development, messages are shown in the
browser instead of being sent.

**Admin panel.** Tables are registered explicitly, with the columns to show and edit, so
private columns never appear by accident. It requires the admin role. Records link to the records they
belong to. An app without a login page, such as an API, gets one inside the panel. Its pages are
HTML templates, so it doesn't depend on the app's Svelte build. It also shows failed jobs and
the last good backup.

**Backups.** A scheduled job copies the database, compresses it and uploads it to S3 or R2.
It can also write to a local folder, but that backup is lost with the server.

- **SQLite:** uses `VACUUM INTO`, which makes a consistent copy while the app runs. The copy
  is opened and checked before upload.
- **Postgres:** runs `pg_dump`, which must be at least as new as the database server.
- **Cleanup:** keeps 7 daily and 4 weekly backups by default.
- **Failures:** a failed backup sends an email.
- **Restore:** writes to a new database and never overwrites the current one.

Backups contain all user data. The bucket must be private and use its own access key. Work
done since the last backup is lost in a restore.

**Storage.** One interface: put, get, delete and signed URLs. R2 accepts S3 requests, so both
use the same code.

**Cache.** Stored in the database by default, so every process sees the same values. Redis is
optional.

**Live updates (SSE).** The default choice for notifications, progress and live lists. The
browser reconnects by itself. A job runs in a different process from the web server, so
messages pass through a small database table by default, or through Redis.

**WebSockets.** For two-way, frequent messages such as games and shared editing. oba adds
groups of connections, the logged-in user, a Svelte helper that reconnects, message size
limits, timeouts and an `Origin` check.

**Translations.** One file per language in `locales/`, used by both Ruby and Svelte. Plural
rules start with a small set of languages.

### Command line

| Command | Does |
|---|---|
| `oba new` | creates a website with login, an account page, an example, an admin panel, icons and search engine files |
| `oba new --api` | creates an API with token login, an example and an admin panel, without pages. Its emails are Svelte files |
| `oba dev` | runs everything for development |
| `oba routes` | lists every URL, its file and its access rule |
| `oba check` | finds mistakes without opening the app |
| `oba check --launch` | also lists placeholders and settings to finish before going online |
| `oba test` | runs the tests |
| `oba build` | builds the frontend |
| `oba start` | runs everything for production |
| `oba add page`, `oba add api` | creates the files and a test |
| `oba add stripe`, `polar`, `ai`, `mcp`, `mail` | also work in an API app, with files that need no pages |
| `oba migrate` | creates, runs and shows migrations |
| `oba console` | opens Ruby with the app loaded |
| `oba backup` | makes, lists and restores backups |

`oba new` and `oba add` write starter code once, and then you own it.

### How the command line feels

The command line is part of the product, so it is designed like a screen, not like a log.

1. **Show what matters, then stop.** Success is short. Details are behind `--verbose`.
2. **Every error says what happened, where, and what to do next.**
3. **Every command ends with the next step**, if there is one.
4. **Never leave the user waiting without a sign.** Work over half a second shows a spinner
   with what is happening, and then how long it took.
5. **Ask only what can't be guessed.** Every question has a default, so Enter always works.
6. **Same look everywhere:** one accent color, green for done, yellow for warnings, red for
   errors. A symbol or word always carries the meaning too, never color alone.

**Creating an app** starts with the logo. Every question is a box, and an answered box turns grey.

```
$ oba new

  ┌ What is the name of your app? ─────────────────────────────┐
  │ my-shop                                                    │
  └────────────────────────────────────────────────────────────┘

  ┌ What do you want to build? ────────────────────────────────┐
  │ › ● Website  Svelte pages, with Ruby behind them           │
  │   ○ API      only Ruby, for apps and other sites           │
  └────────────────────────────────────────────────────────────┘

   INFO  Creating My Shop in my-shop

  Writing files ........................................ 14ms DONE
  Installing gems ...................................... 1.4s DONE
  Installing npm packages ............................. 10.3s DONE
  Preparing the database .............................. 819ms DONE

   INFO  My Shop is ready. Start it with:

  ➜ cd my-shop
  ➜ oba admin you@example.com  opens the admin panel to you
  ➜ oba dev
```

A wrong answer turns the box yellow and says what to do, below it. The typed text stays.

**Developing**

```
$ oba dev

   INFO  My Shop is running

  ➜ App     http://localhost:3000
  ➜ Admin   http://localhost:3000/admin
  ➜ Debug   http://localhost:3000/_oba
  ➜ Mail    http://localhost:3000/_oba/mail

  o open   r restart   t test   c check   q quit

  14:02:11  GET    /notes ................... 2 queries    18ms  200
  14:02:15  POST   /notes ................... 3 queries     9ms  303
  14:02:15  SendWelcome  120ms
```

- Ruby, Vite, Node and jobs share one clean list. Asset requests are hidden.
- It prints lines instead of taking over the screen, so scrolling, copying and searching work.
- When code stops at `binding.irb`, Ruby gets the keyboard and the shortcuts pause.
- If the port is taken, oba uses the next free one and says so.
- If a migration is waiting, it asks to run it.

**Errors**

```
   ERROR  Two files answer the same URL

    GET /notes/:id
      web/notes/_id/page.rb
      web/notes/_slug/page.rb

  ➜ A folder can have only one dynamic part. Rename or remove one of them.
```

App errors show the line of code from the app first. Lines from gems are hidden unless
`--verbose` is used. A mistyped command suggests the closest one.

**Dangerous commands,** such as restoring a backup or undoing a migration in production, say
exactly what will change and ask the user to type the app's name.

**Scripts and CI**

- Every question has an option, such as `oba new myapp --database postgres --yes`.
- Without a terminal, oba never asks. It uses the options, or stops and names what is missing.
- Color and spinners turn off without a terminal or when `NO_COLOR` is set.
- `oba routes`, `oba check` and `oba migrate status` accept `--json`.
- Failure always gives a non-zero exit code. Errors go to standard error.

`thor` reads the commands. oba writes the look itself, using Ruby's `io/console`: `cli/ui.rb` prints
and `cli/prompt.rb` asks. Every command uses them, and tests answer the questions in a pretend terminal.

## Middleware

`oba new` writes the list into `app.rb` in the right order, so it stays visible and can be
changed. The first in the list runs first.

| Middleware | Does |
|---|---|
| `RequestID` | gives each request an ID, used in logs and the debug page |
| `Log` | logs method, path, status and duration |
| `Errors` | turns an exception into a 500 page and logs it |
| `SecureHeaders` | sets a content security policy, HSTS and other safe headers |
| `MaxBody` | limits request size, 1 MB by default |
| `CrossOrigin` | blocks form posts from other sites |
| `Session` | reads and saves the session |

`CORS` is available for the API, and is off unless added.

- **Cross-origin check:** for every request that changes data in `web/`, oba checks the
  browser's `Sec-Fetch-Site` header, and `Origin` if that is missing. Forms need no hidden
  token. The API skips this check because it never accepts session cookies.
- **Rate limits** are a line in the handler, such as `limit 5, per: 60, by: :ip`. Counts are
  stored in the database, or in Redis, so they hold across processes. A form shows the message as
  `errors.form`.
- **Behind a proxy** such as Cloudflare or nginx, the app must name the proxies it trusts.
  Without that, oba ignores `X-Forwarded-For`, because anyone can fake it.

## Authentication

An app can turn on any combination of these, and one user can use several.

| Method | Needs |
|---|---|
| Email and password | mail, for verification and reset |
| Magic link | mail |
| Google, GitHub or another service | a client ID and secret from the service |

oba provides the logic. The app owns the login pages and migrations, which `oba new` writes
as starter code. A user has one role, stored as text. `oba new` starts with `user` and
`admin`.

### Tables

| Table | Holds |
|---|---|
| `users` | email, when it was verified, role, optional password hash |
| `identities` | external logins: provider and the provider's user ID |
| `auth_tokens` | hashed tokens for magic links, verification and reset |
| `sessions` | hashed session IDs, user, expiry |
| `api_tokens` | hashed API tokens, user, name, last use, optional expiry |

### Rules for every method

- The session ID changes at login. Cookies are `HttpOnly`, `Secure` and `SameSite=Lax`.
- Email tokens are random, stored only as hashes, expire quickly and work once.
- Login, magic link and reset forms don't reveal whether an account exists. The signup form does,
  because people need to know, so it is limited to 10 tries per hour and IP address.
- Attempts are limited per email and per IP address.

### Email and password

- Hashed with bcrypt. It ignores everything after 72 bytes, so longer passwords are refused.
- Resetting a password ends the user's other sessions.

### Magic link

- Links expire after 15 minutes.
- Opening the link shows a "Continue" button, and only pressing it logs the user in.
  Otherwise, email scanners that open links would use them up first.

### Other services

- Each service is an adapter in `oba/login/`. It knows the addresses and how to read the person. Everything
  that must be safe is in `oba/login.rb`, once for all of them.
- OAuth authorization code flow with PKCE, `state` and `nonce`, using `net/http`.
- With OpenID Connect, the ID token's issuer, audience, expiry and nonce are checked.
- Users are matched by the service's user ID, not by email, because emails change.
- Only services in the `login` line of `app.rb` have an address. Each has its own place in the session, so that
  an answer from one is never accepted for another.

### Linking accounts

When someone logs in with another service or a magic link and an account with that email already
exists:

- Logins from other services are linked only if the service reports the email as verified.
- If the existing account never verified its email, its password and sessions are removed
  first. Otherwise, an attacker could register someone else's email with a password, wait for
  the real owner to log in, and share the account.

### Not in v1

Two-factor login, passkeys, Apple, teams, and detailed
permissions.

## Payments

`oba/payments` covers one-time payments and subscriptions. Customers pay on the provider's hosted
page and manage their subscription in its customer portal, so card details never reach the app.

The rules below are in `oba/payments.rb`. A provider is a small adapter with seven methods: Stripe through the
official `stripe` gem, and Polar with `net/http`. An app uses one provider at a time.

- **Webhooks are required.** Access is granted from webhooks, not from the success page,
  because a customer can pay and never return to the site.
- **Payment status is checked.** With Stripe, both `checkout.session.completed` and
  `checkout.session.async_payment_succeeded` are handled, because some payments confirm later.
- **Every webhook signature is verified**, and old timestamps are rejected. The webhook route
  is `access :public`, because the signature is its authentication.
- **Events can repeat or arrive out of order.** Processed event IDs are stored, and oba
  fetches the current subscription from the provider instead of trusting the event's copy.
- **Refunds, disputes and fraud warnings** are passed to a class the app must provide.
- **Prices come from the server.** The browser sends a plan name, never a price.
- **Plans protect routes** with `access plan: :pro`.
- **Keys:** use a key that can do little, and a separate sandbox for development.

| Table | Holds |
|---|---|
| `payment_customers` | user, provider and the provider's customer ID |
| `subscriptions` | plan, status and end of the current period |
| `payment_events` | IDs of processed events |

Not in v1: payment forms inside the app, usage-based billing, Stripe Connect and automatic tax.

## AI

`oba/ai` calls Claude (Messages API) and OpenAI (Responses API) through their official gems,
behind one small interface: full answers, streaming, typed output, tools and token usage. Each
provider also accepts its own extra options, and the app can use either gem directly.

- **API keys stay on the server.** The browser talks to a route in the app.
- **The app names the model.** There is no hidden default, because models differ in price and
  are retired over time.
- **Streaming:** if the user leaves, the provider call stops.
- **Every answer has a finish reason:** complete, cut off by the token limit, refused, or
  waiting for a tool. The app must check it.
- **Retries** are done by the official gems. A stream is never retried after text has reached
  the user.
- **History is kept exactly as the provider returned it**, and only added to. Switching
  provider in the middle of a conversation carries over only the text.
- **OpenAI storage is off by default.** oba sends `store: false`.
- **Tool input is untrusted.** It is checked like form input, and tools run with the current
  user's permissions. The number of tool rounds is limited.
- **AI routes should require login and a rate limit**, because every call costs money.

Not in v1: embeddings, vector search, image and audio generation, batch jobs and other
providers.

## MCP

`kind :mcp` makes a route an MCP server. It offers tools from `ai/`, the same classes that `oba/ai` uses, so their input is
checked in one place. The official gem speaks the protocol, because it changes often and has two incompatible generations in use.

- **No sessions.** Each request stands alone, so any process can answer it, and nothing is kept between requests.
- **Access is the normal kind**, with API tokens and limits. Cookies don't count, so it must be in `api/`.
- **A server without tokens checks the `Host` header.** Otherwise a web page could reach one that runs on a developer's computer.
- **Details of errors stay in the log.** The AI only gets messages about its input.

### Login for programs

`oauth true` lets people connect a program by logging in with the browser. `oauth.rb` is a small OAuth 2.1 server for exactly this case:

- **We wrote it ourselves.** The gems that do this need Rails or Roda, and bring options that nobody here needs. There is one way to log in
  (a code with PKCE), one kind of program (without a secret) and no scopes. An outside review matters most here.
- **A token is bound to one MCP server.** It opens nothing else in `api/`. Only hashes are stored.
- **Access tokens last an hour, and refresh tokens change with every use.** An old one that comes back ends the connection. For one minute it
  is accepted, because two windows of a program often renew together.
- **Registration stores nothing.** The program's ID holds its signed name and addresses, so strangers can't fill the database. A new
  `SECRET_KEY` means that programs have to connect again.
- **A program can also be an https address with a file about it,** which is the newer way. The server reads it only for a logged-in user, and
  never from an address inside the network.
- **Mistakes show a page on this site.** They are never sent to the program's address, because anyone can register one.
- **The pages are plain HTML**, like the admin panel, so they work in an API too.

Not in v1: scopes, login for other APIs, prompts, resources and answers in pieces.

## Docker

For a website, `oba new` writes a `Dockerfile` that builds the frontend, installs the gems and copies both
into a small Ruby image with Node. Emails need Node too, so it stays even with SSR turned off. This is also true for an app with only an API.

It also writes a `compose.yaml` with the app, plus Postgres and Redis if they were chosen. With
SQLite, the database file must be on a volume, or it is lost when the container is replaced.

## The oba repository

```
oba/
├── oba.gemspec
├── exe/oba                   # the command
├── lib/
│   ├── oba.rb                # loads the core
│   └── oba/
│       ├── router.rb  handler.rb   # finds the file for a URL, and runs it
│       ├── route_file.rb  show.rb  # reads page.rb and the others, and their show line
│       ├── fields.rb         # params, query and input blocks
│       ├── access.rb  inertia.rb  ssr.rb  seo.rb  types.rb  check.rb
│       ├── middleware.rb  auth.rb  jobs.rb  mail.rb  debug.rb  test.rb
│       ├── admin.rb  backup.rb  storage.rb  cache.rb  live.rb  locales/
│       ├── payments.rb  ai.rb  mcp.rb  oauth.rb  redis.rb  ws.rb      # optional
│       └── cli/  views/      # commands, admin and debug pages
│   └── ruby_lsp/oba/         # suggestions in editors: words.rb, place.rb and the plugin itself
├── client/                   # Vite plugin, SSR program and Svelte helpers
├── templates/                # what `oba new` and `oba add` write: shared, web, api, payments, mcp and ai
├── docs/                     # how to use oba; a test runs the examples
└── test/
```

`oba build` and `oba dev` copy `client/` into the app's `.oba/` folder. The Ruby and JavaScript
parts of oba therefore always have the same version, and there is no npm package to publish.

## Build order

Each stage ends with something usable, and every feature arrives with its tests.

**Stage 1: core**

1. Folder router, `oba routes` and the class loader
2. `params` and `input` blocks, and the `show` line
3. One page rendered on the server and hydrated, in development and production
4. The live connection test, which decides between Puma and Falcon
5. Navigation, layouts, shared data and error pages
6. Actions, form errors, several forms on one page, and file uploads
7. JSON endpoints and TypeScript types
8. Test helpers, `oba check` and a first debug page

The command line look (`cli/ui.rb`) starts with `oba routes` in step 1, and `oba dev` arrives in
step 3.

There is no login yet. In stage 1, every handler must say `access :public`, and the app
refuses to start if one doesn't.

**Stage 2: first release**

9. Config, middleware, database and migrations, with SQLite
10. Sessions, jobs, mail and login
11. `oba new`, `oba start` and the Docker files
12. The `Seo` component, `robots.txt`, `sitemap.xml`, starter icons and `oba check --launch`
13. Postgres support
14. **One small real product, built with oba and put online**
15. Docs, then the one-day test from the philosophy section

**Stage 3: added when a real product needs it**

- Admin, pagination, storage and backups. These come first.
- Payments, cache, live updates, AI, translations, Redis and WebSockets.

A product with real users needs backups before launch. Until oba has them, use the hosting
provider's backups and practice a restore.

## Not in v1

- **Streaming HTML.** Ruby waits for the whole page before responding.
- **Detailed permissions and teams.** One role per user.
- **Plugins.** Rack middleware and ordinary gems are enough.

## Known costs

- **More work than using Rails.** We build and maintain the router, login, jobs and admin.
- **No compiler.** Tests and `oba check` do part of that job, but not all of it.
- **Security is our responsibility** for sessions, login and cross-origin checks. These parts
  need the most tests, and an outside review before other people use oba.
- **A website needs Ruby and Node in production**, so there is no single binary.
- **Inertia can change its protocol.** We follow version 3 and pin the client's version.
- **Folder routing is a convention to learn.** `oba routes` is there to make it visible.

## Decisions

- Ruby instead of Go, because readable code is the first rule.
- Rack instead of Rails.
- Active Record instead of Sequel, because more people know it and it reads better. It brings in
  Active Support, which adds methods to Ruby's own classes.
- Route files without classes. The path already says what a file is.
- Emails in Svelte instead of HTML templates, so there is one way to write markup.
- Inertia's client instead of our own.
- Puma instead of Falcon, after measuring it.
- The JavaScript part ships inside the gem instead of an npm package.
- Folders are routes. oba's first design, in Go, listed them by hand, because Go needs it.
- Login is required by default.
- All stages were built together. The build order is kept as a record.
