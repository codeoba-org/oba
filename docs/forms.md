# Forms

A form has an address, and the file at that address handles it.

```svelte
<Form action="/notes" clear>
  {#snippet children({ errors, processing })}
    <input name="text" />
    {#if errors.text}<p class="error">{errors.text}</p>{/if}
    <button disabled={processing}>Save</button>
  {/snippet}
</Form>
```

```ruby
# web/notes/post.rb
input do
  string :text, required: true, max: 500
end

run do
  current_user.notes.create!(text: input.text)
  redirect "/notes", notice: "Note saved"
end
```

- `run` runs only when the input is right.
- After wrong input the visitor stays on the page and sees the messages. What they typed stays too.
- Input that isn't listed is dropped.
- `clear` empties the fields after success.
- `method="delete"`, `"put"` or `"patch"` go to `delete.rb`, `put.rb` or `patch.rb`.

oba refuses forms that come from other websites, so you don't need a hidden token.

For a rule that needs the database, stop with `invalid`:

```ruby
invalid :email, "This email already has an account" if User.exists?(email: input.email)
```

Rules can also be in the [model](database.md#models). If `create!` or `update!` breaks one, its message appears beside the field.

`errors.form` holds messages that belong to no field, such as "Too many attempts".

Inside [`transaction do`](database.md#several-changes-at-once), `invalid` also undoes what was saved. Without a transaction, check
first and save afterwards.

## Fields

`input`, `params` and `query` use these types:

| Type | Options for input |
|---|---|
| `string` | `min`, `max` (length), `format` (a regular expression), `in` |
| `integer`, `float` | `min`, `max`, `in` |
| `boolean` | an unticked checkbox is `false` |
| `date`, `time` | a time without a zone is read as UTC |
| `file` | `max_size` (1 MB if you don't say), `types` |
| `object` | needs a block with its fields |
| `list` | needs a block or `of: :string`; `min`, `max` (number of items) |

Every input field can have `required: true` or `default:`. Without them, a missing value is `nil`, and a missing list is `[]`.

**A text field that is left empty is `""`, not `nil`**, and `default:` doesn't replace it. To save `nil`, write `input.name.presence`.

Messages use the field's name. To change it, or to translate it, add `{ "fields": { "text": "Your note" } }`
to the [language file](languages.md).

## Several forms on one page

Give every form its own address, and so its own file. A folder can have an action without a page.

```
web/settings/
├── page.svelte          shows both forms
├── page.rb
├── profile/post.rb      POST /settings/profile
└── password/post.rb     POST /settings/password
```

```ruby
# web/settings/page.rb
show name: :string?, photo: :string?

load do
  { name: current_user.name, photo: current_user.photo && Oba.storage.url(current_user.photo) }
end
```

```svelte
<!-- web/settings/page.svelte -->
<script lang="ts">
  import { Form, Seo } from '$oba'
  import type { PageProps } from '$oba/types'

  let { name, photo }: PageProps<'settings'> = $props()
</script>

<Seo title="Settings" />

<h2>Profile</h2>
{#if photo}<img src={photo} alt="You" width="96" />{/if}
<Form action="/settings/profile" enctype="multipart/form-data">
  {#snippet children({ errors, processing })}
    <label>
      Name <input name="name" value={name} />
      {#if errors.name}<p class="error">{errors.name}</p>{/if}
    </label>
    <label>
      Photo <input name="photo" type="file" accept="image/png,image/jpeg" />
      {#if errors.photo}<p class="error">{errors.photo}</p>{/if}
    </label>
    <button disabled={processing}>Save</button>
  {/snippet}
</Form>

<h2>Password</h2>
<Form action="/settings/password" clear>
  {#snippet children({ errors, processing })}
    <label>
      New password <input name="password" type="password" autocomplete="new-password" />
      {#if errors.password}<p class="error">{errors.password}</p>{/if}
    </label>
    <button disabled={processing}>Change password</button>
  {/snippet}
</Form>
```

```ruby
# web/settings/password/post.rb
access :recent

input do
  string :password, required: true, min: 10, max: 72
end

run do
  invalid :password, "This password is too long" if input.password.bytesize > Oba::Auth::MAX_PASSWORD_BYTES

  Oba::Auth.set_password(current_user, input.password)
  Oba::Auth.end_sessions(current_user, except: request.login_session)
  redirect "/settings", notice: "Password changed"
end
```

Each form keeps its own errors, even when both have a field with the same name. Sending one form
doesn't touch what was typed in the other.

- **The same form for many rows**, such as a delete button per note, posts to `/notes/5`. One file handles all.
- **Two buttons in one form** that do different things should be two forms. If they differ only in a value,
  make it an input: `string :status, in: %w[draft published]`.

## Uploads

```ruby
# web/settings/profile/post.rb
input do
  string :name, max: 100
  file :photo, max_size: "5 MB", types: ["image/png", "image/jpeg"]
end

run do
  current_user.update!(name: input.name)
  save_photo if input.photo
  redirect "/settings", notice: "Saved"
end

def save_photo
  key = "photos/#{SecureRandom.uuid}"
  Oba.storage.put(key, input.photo)
  old = current_user.photo
  current_user.update!(photo: key)
  Oba.storage.delete(old) if old
end
```

```ruby
# migrations/..._add_profile_to_users.rb
add_column :users, :name, :string
add_column :users, :photo, :string
```

Longer steps go into methods below `run`, such as `save_photo` here.

oba reads the type from the file's content, not from its name. The size limit of the request grows to
fit the declared files. An upload has `path`, `name`, `type` and `size`. Never use `name` as a file name on the server.

## Without JavaScript

Forms also work before JavaScript has loaded, or without it. The page then loads again after sending.
Messages still appear, but after an error the visitor has to type again.

## More control

`useForm` keeps the values in your code:

```svelte
<!-- web/feedback/page.svelte -->
<script lang="ts">
  import { useForm } from '$oba'

  const form = useForm('/feedback', { text: '' })
</script>

<textarea bind:value={form.text}></textarea>
<p>{500 - form.text.length} letters left</p>
{#if form.errors.text}<p class="error">{form.errors.text}</p>{/if}
<button onclick={() => form.send({ onSuccess: () => form.reset() })} disabled={form.processing}>Send</button>
```

```ruby
# web/feedback/post.rb
input do
  string :text, required: true, max: 500
end

run do
  Oba.log.info("feedback", user: current_user.id, text: input.text)
  redirect "/feedback", notice: "Thank you"
end
```

For another method, add it at the end: `useForm('/notes/5', { text }, 'patch')`. `useForm` needs JavaScript.
