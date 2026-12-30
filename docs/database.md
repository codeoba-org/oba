# Database

oba uses Active Record, the database part of Rails, without the rest of Rails. This page has the basics, and the
[Active Record guide](https://guides.rubyonrails.org/active_record_querying.html) has everything else.

`DATABASE_URL` picks the database:

```
DATABASE_URL=sqlite://data/app.db
DATABASE_URL=postgres://user:password@localhost/myapp
```

SQLite is a good start: one file and no server. Choose Postgres when several servers need the same data. `oba new` asks which one
you want. To change later, run `bundle add pg` and set `DATABASE_URL`. Your data doesn't move by itself.

## Migrations

```
oba migrate new add_color_to_notes   # writes a file
oba migrate                          # runs what is waiting
oba migrate status
oba migrate undo                     # undoes the last one
```

```ruby
# migrations/..._add_color_to_notes.rb
add_column :notes, :color, :string
```

A migration file has only the changes themselves. The Rails guides show the same lines inside a class with a
`change` method, which you leave out here. All words are in the
[migration guide](https://guides.rubyonrails.org/active_record_migrations.html).

Don't change a migration that has run online. Write a new one.

## Models

A model is a class in `models/`. It knows nothing about pages or requests.

```ruby
# models/note.rb
class Note < ActiveRecord::Base
  belongs_to :user

  validates :text, length: { maximum: 500 }

  scope :containing, ->(text) { where("lower(text) LIKE lower(?) ESCAPE '\\'", "%#{sanitize_sql_like(text)}%") }
end
```

```ruby
user.notes                              # all notes of this user
user.notes.order(id: :desc).limit(10)
user.notes.containing("milk").count
user.notes.find(5)                      # answers 404 if this user has no note 5
user.notes.find_by(text: "Buy milk")    # or nil

note = user.notes.create!(text: "Buy milk")
note.update!(text: "Buy bread")
note.destroy!
```

Use the names with `!`. They stop with an error if something can't be saved. The ones without it only return `false`,
which is easy to miss.

`created_at` and `updated_at` fill themselves. Times are UTC.

Avoid callbacks such as `after_create`. Code that runs by itself is hard to find later. Write a method and call it.

To show notes together with their users, add `includes(:user)`. Without it, every note makes one more query.
The [debug page](testing.md#the-debug-page) shows the queries of each request.

## Safe SQL

`where(text: text)` is always safe. If you write SQL yourself, pass values separately:

```ruby
Note.where("text = ?", text)        # safe
Note.where("text = '#{text}'")      # oba check reports this
```

For a query that no model fits, `sql` returns hashes. It works in pages, forms and jobs:

```ruby
rows = sql("SELECT role, count(*) AS total FROM users WHERE created_at > ? GROUP BY role", Date.today - 7)
rows.first[:total]
```

## Several changes at once

```ruby
transaction do
  order = current_user.orders.create!(total: 20)
  SendReceipt.later(order.id)
end
```

Everything is saved, or nothing. This includes jobs and [live messages](live.md). An email can't be taken back, so send it from a job.

An error undoes the changes, and so do [`invalid`](forms.md), `not_found` and `forbidden`. `redirect` keeps them.

## Long lists

```ruby
# web/search/page.rb
query do
  string :text, default: ""
end

show notes: [:id, :text], pages: :pages

load do
  pages = paginate(current_user.notes.containing(query.text).order(id: :desc), per: 20)
  { notes: pages.items, pages: }
end
```

`paginate` reads the page number from the address, such as `/search?page=2`.

```svelte
<!-- web/search/page.svelte -->
<script lang="ts">
  import { Pagination } from '$oba'
  import type { PageProps } from '$oba/types'

  let { notes, pages }: PageProps<'search'> = $props()
</script>

<form><input name="text" aria-label="Search" /> <button>Search</button></form>

{#each notes as note (note.id)}<p>{note.text}</p>{/each}
<Pagination {pages} />
```

For feeds and very long lists, continue after the last id. This stays fast. Declare `integer :after` in the `query` block:

```ruby
notes, next_id = Oba::Pagination.after(current_user.notes, after: query.after, per: 20)
```

## Cache

```ruby
stats = Oba.cache.fetch("stats", expires_in: 300) { slow_stats }
Oba.cache.delete("stats")
```

Values are kept as JSON in the database, or in Redis if `REDIS_URL` is set. Hashes come back with text keys:
`stats["total"]`. Without `expires_in`, a value stays for
an hour. `get` and `set` exist too. Put the user's id in the key when the value belongs to a user.
