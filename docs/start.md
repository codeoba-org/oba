# Your first app

You will build a list of bookmarks: a page, a form, a delete button and a test.

## Before you start

You need Ruby 3.4 or later and Node 22 or later. oba isn't on RubyGems yet, so run it from its source:

```
git clone https://github.com/codeoba-org/oba.git
cd oba
bundle install
alias oba="$PWD/exe/oba"        # for this terminal
```

Put the `alias` line, with the full path, into your shell's settings to have `oba` in every terminal.

## Create it

```
oba new myapp
cd myapp
oba dev
```

`oba new` asks a few questions. Enter accepts the default. Open <http://localhost:3000>, sign up,
and look at the example notes. Emails aren't sent on your computer: read them at
<http://localhost:3000/_oba/mail>.

Your editor can [suggest oba's words](editor.md) while you type.

Leave `oba dev` running and use a second terminal for the next steps. Changes to Ruby and Svelte
files show up when you save.

## A table and a model

```
oba add model bookmark
```

This writes a model and a migration. Open the migration and make it look like this:

```ruby
# migrations/..._create_bookmarks.rb
create_table :bookmarks do |t|
  t.belongs_to :user, null: false, foreign_key: { on_delete: :cascade }
  t.string :title, null: false
  t.string :url, null: false
  t.timestamps
end
```

Run it, or answer yes when `oba dev` offers to:

```
oba migrate
```

Connect it to the user, with the line `has_many :bookmarks`:

```ruby
# models/user.rb
class User < ActiveRecord::Base
  ROLES = %w[user admin]

  has_many :notes
  has_many :bookmarks

  normalizes :email, with: ->(email) { email.strip.downcase }
  validates :email, presence: true
  validates :role, inclusion: { in: ROLES }

  def verified? = verified_at.present?
  def admin? = role == "admin"
end
```

## A page

The folder is the URL. `web/bookmarks/page.rb` answers `GET /bookmarks`.

```ruby
# web/bookmarks/page.rb
access :user

show bookmarks: [:id, :title, :url]

load do
  { bookmarks: current_user.bookmarks.order(id: :desc) }
end
```

`access` says who can open the page: here, logged-in users. `show` lists what the browser gets. Nothing else
in the table can reach it. `load` gets the data.

```svelte
<!-- web/bookmarks/page.svelte -->
<script lang="ts">
  import { Form, Seo } from '$oba'
  import type { PageProps } from '$oba/types'

  let { bookmarks }: PageProps<'bookmarks'> = $props()
</script>

<Seo title="Bookmarks" />

<h1>Bookmarks</h1>

<Form action="/bookmarks" clear>
  {#snippet children({ errors, processing })}
    <label>
      Title
      <input name="title" />
      {#if errors.title}<p class="error">{errors.title}</p>{/if}
    </label>
    <label>
      Address
      <input name="url" type="url" />
      {#if errors.url}<p class="error">{errors.url}</p>{/if}
    </label>
    <button disabled={processing}>Save</button>
  {/snippet}
</Form>

{#each bookmarks as bookmark (bookmark.id)}
  <p>
    <a href={bookmark.url} rel="noopener">{bookmark.title}</a>
  </p>
  <Form action="/bookmarks/{bookmark.id}" method="delete">
    {#snippet children()}<button class="quiet">Delete</button>{/snippet}
  </Form>
{/each}
```

## Save and delete

The form posts to `/bookmarks`, so its file is `web/bookmarks/post.rb`:

```ruby
# web/bookmarks/post.rb
access :user

input do
  string :title, required: true, max: 200
  string :url, required: true, max: 2000, format: %r{\Ahttps?://}
end

run do
  current_user.bookmarks.create!(title: input.title, url: input.url)
  redirect "/bookmarks", notice: "Saved"
end
```

`run` only runs when the input is right. Otherwise the messages appear beside the fields.

Folders that start with `_` are the changing parts of a URL:

```ruby
# web/bookmarks/_id/delete.rb
access :user

run do
  current_user.bookmarks.find(params.id).destroy!
  redirect "/bookmarks", notice: "Deleted"
end
```

The search starts at `current_user`, so nobody can delete someone else's bookmark. For a wrong id,
`find` answers 404.

## A test

```ruby
# test/bookmarks_test.rb
require_relative "test_helper"

class BookmarksTest < Oba::Test
  def test_saving_a_bookmark
    login create_user
    post "/bookmarks", { title: "Ruby", url: "https://www.ruby-lang.org" }
    assert_redirect "/bookmarks"
    follow_redirect
    assert_equal ["Ruby"], props[:bookmarks].map { it[:title] }
  end

  def test_the_address_must_be_a_web_address
    login create_user
    post "/bookmarks", { title: "Bad", url: "javascript:alert(1)" }
    assert_invalid :url
  end

  def test_nobody_can_delete_someone_elses_bookmark
    bookmark = create_user.bookmarks.create!(title: "Mine", url: "https://example.com")
    login create_user
    delete "/bookmarks/#{bookmark.id}"
    assert_status 404
  end
end
```

```
oba test
oba check
```

`oba check` finds mistakes that tests can miss, such as a wrong type in a Svelte file.

## See it in the admin panel

Add a line to the `admin` block in `app.rb`:

```ruby
table Bookmark, show: [:title, :url, :user_id], edit: [:title, :url], search: [:title]
```

Make yourself an admin with `oba admin you@example.com`, and open <http://localhost:3000/admin>. You can now search,
change and delete the bookmarks of every user.

Next: [Routes and access](routes.md) and [Forms](forms.md).
