# Pages

A page is two files in one folder: `page.rb` gets the data and `page.svelte` shows it.

```ruby
# web/posts/_slug/page.rb
access :public

show post: [:title, :text, :published_at]

load do
  { post: Post.find_by!(slug: params.slug) }
end
```

```svelte
<!-- web/posts/_slug/page.svelte -->
<script lang="ts">
  import { Seo } from '$oba'
  import type { PageProps } from '$oba/types'

  let { post }: PageProps<'posts/_slug'> = $props()
</script>

<Seo title={post.title} type="article" />

<h1>{post.title}</h1>
<p>{post.text}</p>
```

The examples in these docs use this table and model:

```ruby
# migrations/..._create_posts.rb
create_table :posts do |t|
  t.string :slug, null: false, index: { unique: true }
  t.string :title, null: false
  t.text :text, null: false
  t.datetime :published_at
  t.timestamps
end
```

```ruby
# models/post.rb
class Post < ActiveRecord::Base
  scope :published, -> { where.not(published_at: nil) }
end
```

## Show

`show` is the list of what the browser gets. `load` returns whole records, and oba sends only the listed
fields. A new column never becomes public by accident.

```ruby
show notes: [:id, :text]                           # many notes, because the name is plural
show note: [:id, :text]                            # one note
show note: [:id, :text, user: [:email]]            # with fields of the user it belongs to
show title: :string, count: :integer               # any other value
```

oba finds the model by the name and reads the types from the database. For anything else, write the type:

| You write | For |
|---|---|
| `:string`, `:integer`, `:float`, `:boolean`, `:date`, `:time` | one value |
| `:string?` | a value that can be `nil`. Works with all the types above |
| `[:string]` | a list of values |
| `{ today: :integer, week: :integer }` | a hash |
| `[{ day: :date, total: :integer }]` | a list of hashes |
| `note: [:id, short: :string]` | `short` is a method of the model, not a column |
| `newest: many(Post, :id, :title)` | records under another name |
| `author: one(User, :email, optional: true)` | one record under another name, which can be `nil` |
| `pages: :pages` | the page numbers of a [long list](database.md#long-lists) |

You can write several in one `show` line, but use only one `show` line per file:

```ruby
show note: [:id, :text],
     newest: many(Note, :id, :text),
     total: :integer
```

If `load` forgets something or returns the wrong type, you get an error that names it, also in production.

Dates and times arrive in Svelte as text, such as `"2026-05-31T09:00:00.000Z"`. Make a date of it with `new Date(post.published_at)`.

oba writes the types to `web/oba.gen.ts`. If you rename a field in Ruby, `oba check` shows every Svelte
file that still uses the old name. Commit this file.

A page without `page.rb` shows no data and needs a login. To make it public, add a `page.rb` with `access :public`.

## Links

```svelte
<script lang="ts">
  import { Link, router } from '$oba'
</script>

<Link href="/notes">Notes</Link>
<button onclick={() => router.reload()}>Refresh</button>
```

`Link` changes the page without a full reload. Use a plain `<a>` for other sites and for files.

## Layouts

`layout.svelte` wraps every page in its folder and in the folders below. `web/layout.svelte` wraps them all.

```svelte
<!-- web/posts/layout.svelte -->
<script lang="ts">
  import type { Snippet } from 'svelte'
  let { children }: { children: Snippet } = $props()
</script>

<article>{@render children()}</article>
```

## Data for every page

Layouts have no `load`. What every page needs comes from `web/shared.rb`:

```ruby
show email: :string?

load do
  { email: current_user&.email }
end
```

```svelte
<script lang="ts">
  import { getShared, getFlash, getSite, getUrl } from '$oba'

  const shared = $derived(getShared())   // from web/shared.rb
  const flash = $derived(getFlash())     // from redirect "/", notice: "Saved"
</script>
```

It runs on every page, so keep it fast.

## Errors

`web/error.svelte` is the page for every error, such as 404, 403 and 500. It gets `status` and `message`. It has no layout around it,
because the layout may be what failed. In development you see the error itself, with your line of code.

## Two rules for Svelte files

Pages run on the server first, so:

- Use `window`, `document` and `localStorage` only inside `onMount`, `$effect` or event handlers.
- Never keep a visitor's data in a variable outside the component, such as in a `.svelte.ts` file. All
  visitors share the server, so others could see it.

If drawing a page on the server fails, oba logs it and the browser draws the page instead.
To turn server rendering off, write `ssr false` in `app.rb`. Search engines and link previews then
see less. Production still needs Node while there are Svelte files in `mail/`.
