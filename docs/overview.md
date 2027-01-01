# How oba works

oba is a full stack framework for Ruby and Svelte. Ruby owns the URLs, the data and the rules. Svelte draws the pages,
first on the server and then in the browser. This page explains the few ideas that everything else is built on.

To start with code instead, go to [Your first app](start.md).

## The folder is the URL

There is no list of routes. A file answers the address of its folder, and its name says which method:

```
web/notes/page.rb           GET /notes, the data
web/notes/page.svelte       GET /notes, what it looks like
web/notes/post.rb           POST /notes, a form
web/notes/_id/delete.rb     DELETE /notes/5
api/notes/get.rb            GET /api/notes, JSON for other programs
```

To find the code behind an address, open that folder. `oba routes` lists them all. More in [Routes and access](routes.md).

## One short file per page or form

A route file has no class around it. It reads from top to bottom: who may open it, what comes in, what goes out, and
the code. This is a whole `web/notes/page.rb`:

```ruby
access :user

show notes: [:id, :text]

load do
  { notes: current_user.notes.order(id: :desc) }
end
```

There is no `before_action` and nothing is inherited. Everything that decides what this page does is in this file.

## Closed until you open it

The easy way is also the safe one:

| If you forget | This happens |
|---|---|
| the `access` line | the page asks for a login, and the API for a token |
| a field in `show` | it isn't sent, and `oba check` names the Svelte file that wanted it |
| a field in `input` | the value is dropped before your code sees it |
| to check a form's sender | nothing, because oba refuses forms from other sites |

One thing stays your job: oba can't know who owns a record. Start searches at the user, `current_user.notes.find(params.id)`.

## What happens when somebody opens a page

1. Ruby finds the folder and checks `access`.
2. `load` runs, and oba keeps only the fields that `show` lists.
3. Node draws the Svelte page with this data. The browser gets complete HTML, so search engines and slow phones see the page.
4. Svelte takes over in the browser.
5. After a click on a `Link`, Ruby runs the same `load` and sends only the data. The page changes without a full reload.

A form goes the same way: `input` is checked, `run` does the work, and a redirect shows the next page.

Between Ruby and Svelte, oba speaks the protocol of [Inertia](https://inertiajs.com). You never write an API for your own pages.

## What is in an app

| Folder or file | Holds |
|---|---|
| `app.rb` | [settings](settings.md) and middleware |
| `web/` | [pages](pages.md) and [forms](forms.md) |
| `api/` | [JSON](api.md) for other programs |
| `models/`, `migrations/` | the [database](database.md) |
| `jobs/`, `mail/` | [background work and email](jobs-and-email.md) |
| `ai/` | tools that an AI may use, in your [chats](ai.md#tools) or an [MCP server](mcp.md) |
| `locales/` | [translations](languages.md) |
| `public/` | files that are sent as they are |
| `test/` | [tests](testing.md) |

`web/` and `api/` both use `models/`, and never each other. Models know nothing about requests.

## Is oba right for you?

It fits a product with accounts, forms and data, made by one person or a small team who want to read all of their code.

Choose something else if you need one of these:

- **Teams and detailed permissions.** A user has one role.
- **Login with two factors or passkeys.** oba has passwords, email links, and [other services](login.md#google-github-and-others) such as Google.
- **HTML that arrives in pieces.** The whole page is ready before it is sent.
- **A server without Node.** Node draws pages and emails, next to Ruby. An app without emails can [turn it off](pages.md#two-rules-for-svelte-files).
- **A framework with years behind it.** This is a beta, and nobody outside the project has reviewed its security yet.

Why it is built this way is in the [architecture notes](../ARCHITECTURE.md).
