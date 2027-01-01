---
name: oba
description: Build and change apps made with oba, the full stack framework for Ruby and Svelte. Use whenever a project has a Gemfile with `gem "oba"`, an `app.rb` with `Oba.app do`, or folders such as `web/notes/page.rb` beside `page.svelte`, and the task touches pages, forms, routes, access, models, migrations, jobs, email, an API, live updates, payments, AI or tests. oba is not Rails, not SvelteKit and not inertia-rails, so read this before writing code.
---

# Building with oba

oba is new, and you know little about it. **Its docs come with the gem and match the installed version. Read the page for your
task before you write code**, instead of guessing from Rails or SvelteKit:

```
ls "$(bundle show oba)/docs"
```

| Task | Read |
|---|---|
| how it all fits together | `overview.md` |
| URLs, `access`, `limit`, helpers | `routes.md` |
| `show`, layouts, shared data, links | `pages.md` |
| `input`, field types, errors, uploads | `forms.md` |
| models, migrations, long lists, cache, own SQL | `database.md` |
| login, roles, API tokens | `login.md` |
| background work, schedules, email | `jobs-and-email.md` |
| JSON for other programs, webhooks, downloads | `api.md` |
| SSE and WebSockets | `live.md` |
| Stripe, Polar, Claude and OpenAI | `payments.md`, `ai.md` |
| tools for other AI programs (MCP) | `mcp.md` |
| files, translations, search engines, admin | `files.md`, `languages.md`, `seo.md`, `admin-and-backups.md` |
| test helpers | `testing.md` |
| `app.rb` and environment variables | `settings.md` |
| an error you don't understand | `problems.md` |

## The shape of an app

The folder is the URL and the file name is the method. A folder that starts with `_` is a changing part: `web/notes/_id/` is
`/notes/:id`, read as `params.id`. A folder `sign_in` is `/sign-in`.

```ruby
# web/notes/page.rb: GET /notes
access :user

show notes: [:id, :text]          # everything the browser gets, and nothing else

load do
  { notes: current_user.notes.order(id: :desc) }
end
```

```svelte
<!-- web/notes/page.svelte -->
<script lang="ts">
  import { Form, Seo } from '$oba'
  import type { PageProps } from '$oba/types'

  let { notes }: PageProps<'notes'> = $props()
</script>

<Seo title="Notes" />

<Form action="/notes" clear>
  {#snippet children({ errors, processing })}
    <label>
      Note <input name="text" />
      {#if errors.text}<p class="error">{errors.text}</p>{/if}
    </label>
    <button disabled={processing}>Save</button>
  {/snippet}
</Form>

{#each notes as note (note.id)}<p>{note.text}</p>{/each}
```

```ruby
# web/notes/post.rb: POST /notes
access :user

input do
  string :text, required: true, max: 500
end

run do
  current_user.notes.create!(text: input.text)
  redirect "/notes", notice: "Note saved"
end
```

In `api/`, files are named `get.rb`, `post.rb` and so on. They use `input`, `show` and `run`, and `run` returns a hash.

## Rules

1. **Write `access` in every route file**, also when it is the default. Never use `access :public` to make an error go away.
2. **Start searches at the user:** `current_user.notes.find(params.id)`, never `Note.find(params.id)`. `access` can't know who owns a record.
3. **List only what the page uses in `show`.** Never list hashes, tokens or other people's emails.
4. **One form, one address, one file.** Two forms on a page post to two folders. Don't look at a button's name to decide what to do.
5. **Forms end with `redirect`.** For a rule that needs the database: `invalid :email, "Already used"`. It undoes a `transaction do` around it.
6. **Use `create!`, `update!` and `destroy!`.** No callbacks such as `after_create`: write a method and call it.
7. **Pass ids to jobs, not records**, and write jobs so that running twice does no harm. Send email from jobs.
8. **Pass values to SQL separately:** `where("text = ?", text)`.
9. **Add a `limit`** to every form that sends email, costs money or checks a password.
10. **`web/` and `api/` never use each other.** Shared code goes into `models/`. Models know nothing about requests.

## Habits from other frameworks that are wrong here

| You may want to write | In oba |
|---|---|
| a controller, `before_action`, `config/routes.rb` | a route file in a folder, with an `access` line |
| `params[:note][:text]`, `params.require` | `input.text`, declared in `input do` |
| `params[:id]` | `params.id` |
| `render json: note` | return a hash, and list its fields in `show` |
| `render inertia:`, `inertia_share` | `load`, and `web/shared.rb` |
| `class X < ActiveRecord::Migration[8.0]` with `change` | only the lines inside, such as `add_column :notes, :color, :string` |
| `before_action` as middleware | `access`, `limit` or a method in the route file. Middleware is for every request, see `settings.md` |
| `ApplicationRecord`, `ApplicationJob`, `perform_later` | `ActiveRecord::Base`, `Oba::Job` with `call`, `SendWelcome.later(user.id)` |
| `UserMailer.welcome(user).deliver_later` | `send_mail "welcome", to: user.email, subject: "Hi", name: user.name` with `mail/welcome.svelte` |
| `+page.svelte`, `+page.server.ts`, `$app/navigation` | `page.svelte`, `page.rb`, `router` from `$oba` |
| `export let data`, `<slot />`, `on:click` | `$props()`, `{@render children()}`, `onclick` (Svelte 5) |
| `fetch('/api/...')` from your own page | `load` for reading, `Form` or `useForm` for writing |
| a CSRF token in a form | nothing. oba checks where forms come from |
| `window` at the top of a component | only in `onMount`, `$effect` or event handlers, because the server draws the page first |

If you are not sure that a word exists, search the docs for it. Don't invent options.

## How to work

1. Look first: `bundle exec oba routes` shows every URL, its file and its access. Read a neighbouring route and follow its style.
2. Let oba write the start: `oba add page blog/_slug`, `oba add api notes --method post`, `oba add model post`,
   `oba add job clean_up`, `oba add mail invoice`. It never overwrites a file.
3. After changing a migration: `oba migrate`. Never edit a migration that has run online. Write a new one.
4. Write a test for what changed. For private data, also test that **another** user gets 404:

   ```ruby
   def test_nobody_sees_someone_elses_note
     note = create_user.notes.create!(text: "private")
     login create_user
     get "/notes/#{note.id}"
     assert_status 404
   end
   ```

5. Run both, and fix what they say:

   ```
   bundle exec oba check
   bundle exec oba test
   ```

`oba check --json`, `oba routes --json` and `oba migrate status --json` are easier to read for you. `web/oba.gen.ts` is generated: never edit it, run
`oba types` and commit it. `.oba/` is a copy of oba's own code: don't edit it either.

You are done when `oba check` and `oba test` both pass. If one doesn't, say so and show its output.
