<img src="brand/oba-logo.svg" alt="oba" width="260">

A full stack framework for Ruby and Svelte.

Ruby owns the URLs, the data and the rules. Svelte draws the pages, first on the server and then
in the browser. Each page and form is one short file, and the folder it's in is its URL.

```ruby
# web/hello/page.rb
access :public

show name: :string

load do
  { name: current_user&.email || "stranger" }
end
```

```svelte
<!-- web/hello/page.svelte -->
<script lang="ts">
  import { Seo } from '$oba'
  import type { PageProps } from '$oba/types'

  let { name }: PageProps<'hello'> = $props()
</script>

<Seo title="Hello" />

<h1>Hello, {name}</h1>
```

> **This is a beta.** Things can still change between versions, and nobody outside the project has reviewed oba's security yet. Try it, build
> something small, and [tell us](https://github.com/codeoba-org/oba/issues) what breaks. Wait with payments and other people's sensitive data.

## What is in the box

- Login with a password, an email link, Google or GitHub
- SQLite or Postgres with Active Record, migrations, background jobs and schedules
- Forms with checked input, rate limits and safe defaults
- Emails written in Svelte, file storage (disk, S3, R2), cache, translations
- Live updates, WebSockets, payments with Stripe or Polar, Claude and OpenAI, MCP servers
- An admin panel for websites and APIs, database backups, search engine tags and a sitemap
- A debug page, test helpers and one command: `oba`

## Start

You need Ruby 3.4 or later and Node 22 or later.

oba is not on RubyGems yet, so use it from its source:

```
git clone https://github.com/codeoba-org/oba.git
cd oba
bundle install
alias oba="$PWD/exe/oba"

cd ~/Code
oba new myapp          # or, for an API without pages: oba new myapp --api
cd myapp
oba dev
```

Then follow [Your first app](docs/start.md).

If you work with an AI agent, run `oba add skills` in your app. It teaches Claude Code, Codex and others how oba works.

## Docs

| Read | To learn |
|---|---|
| [How oba works](docs/overview.md) | the few ideas behind everything, and if oba is right for you |
| [Your first app](docs/start.md) | build something small, step by step |
| [Routes and access](docs/routes.md) | how folders become URLs, and who can open them |
| [Pages](docs/pages.md) | what a page shows, layouts, shared data, links |
| [Forms](docs/forms.md) | input, errors, several forms on one page, uploads |
| [Login](docs/login.md) | users, sessions, Google, GitHub, API tokens |
| [Database](docs/database.md) | models, migrations, pagination, cache |
| [Jobs and email](docs/jobs-and-email.md) | background work, schedules, email |
| [Files](docs/files.md) | storing uploads on disk, S3 or R2 |
| [API and webhooks](docs/api.md) | JSON for other programs, downloads |
| [Live updates](docs/live.md) | server to browser, and WebSockets |
| [Payments](docs/payments.md) | subscriptions and one-time payments with Stripe or Polar |
| [AI](docs/ai.md) | Claude and OpenAI, streaming, tools |
| [MCP servers](docs/mcp.md) | tools for Claude Code, Cursor and others |
| [Search engines](docs/seo.md) | titles, previews, sitemap, llms.txt |
| [Languages](docs/languages.md) | translations in Ruby and Svelte |
| [Admin and backups](docs/admin-and-backups.md) | the admin panel, copies and restores |
| [Your editor](docs/editor.md) | suggestions and explanations for oba's words |
| [Testing and debugging](docs/testing.md) | tests, `oba check`, the debug page |
| [Settings](docs/settings.md) | `app.rb`, middleware, environment variables |
| [Commands](docs/commands.md) | everything `oba` can do |
| [Going online](docs/deploy.md) | Docker, processes, launch list |
| [AI agents](docs/agents.md) | skills for Claude Code, Codex and others |
| [When something goes wrong](docs/problems.md) | errors, and what to do |

Why oba is built this way: [ARCHITECTURE.md](ARCHITECTURE.md).

An *oba* is a camp of nomads: a few felt tents that belong together, quickly put up, with everything you need inside.

To change oba itself, read [CONTRIBUTING.md](CONTRIBUTING.md). For a security problem, read [SECURITY.md](SECURITY.md).

oba is free to use under the [MIT license](LICENSE).
