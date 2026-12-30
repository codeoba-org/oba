# When something goes wrong

oba's errors say what happened, where, and what to do. This page is for the ones that need more words.

Three places to look, in this order:

1. **The terminal with `oba dev`.** Errors appear there with your own line of code first.
2. **`oba check`.** It finds unknown words, waiting migrations and type errors without opening a page.
3. **The [debug page](testing.md#the-debug-page)**, <http://localhost:3000/_oba>. It shows the queries, props, emails and errors of each request.

## The app doesn't start

**Two files answer the same URL.** A folder can have only one dynamic part, so `_id/` and `_slug/` can't be side by side.
`id/` beside `_id/` is refused too. Rename one.

**... can't be a URL folder.** Folder names use a-z, 0-9 and `_`. For a dash in the address, write an underscore: `sign_in/` becomes `/sign-in`.

**... requires login, but this app has no users.** The app was made without login. Add `access :public` to the file.

**Some settings are missing or wrong.** The list names every variable. On your computer they go into `.env`, and online
into the environment. oba doesn't read `.env` in production or in tests.

**A class name doesn't match its file.** `models/order_item.rb` must define `OrderItem`.

**The database can't be reached.** Check `DATABASE_URL`. Postgres must be running, and the database must exist.

## A page shows an error

**The `show` line can't be used.** The message names the field. Usually one of these:

- There is no model with this name. Say which one: `newest: many(Post, :id, :title)`.
- It is a method and not a column. Give its type: `short: :string`.

**A value is missing or has the wrong type.** `load` must return everything in `show`. If a value can be `nil`, add a question
mark: `:string?`.

**oba uses the name ... itself.** `errors`, `shared`, `flash`, `locale` and `site` are taken. Choose another name.

**`window` is not defined.** The page is drawn on the server first. Use `window`, `document` and `localStorage` only inside
`onMount`, `$effect` or event handlers.

**404, but the file exists.** Look at `oba routes`. If the route is there, `find` didn't find the record, or a value in
`params` or `query` has the wrong type.

## A form does nothing

- **The page reloads without a message.** The field has no place for its error. Show `errors.text` beside it, and
  `errors.form` for messages that belong to no field.
- **A value is always `nil`.** It isn't listed in `input do`, or the `name` in Svelte is different.
- **An upload is missing.** The form needs `enctype="multipart/form-data"`.
- **403.** The form came from another site, or the user doesn't have the role that `access` asks for.
- **Login works, but the next page asks for it again.** `SITE_URL` starts with `https://`, and you opened the site with `http://`.
  The browser then doesn't keep the cookie.
- **"Too many attempts" for everybody.** Behind a proxy all visitors share one address. Set
  [`trust_proxies`](settings.md#behind-a-proxy).

## The API answers with an error

| Answer | Usually |
|---|---|
| 401 | no token, or an old one. Send `Authorization: Bearer ...`. Cookies don't work here |
| 403 | the user has the wrong role or plan, or an email that isn't verified |
| 404 | nothing found, or a wrong value in the address |
| 405 | the address exists, but not with this method |
| 422 | wrong input. `fields` in the answer says which |
| 429 | a `limit`. `retry-after` says how many seconds to wait |
| an empty 204 | the file has no `show` line |

## Emails and jobs

**An email doesn't arrive on your computer.** It isn't sent there. Read it at <http://localhost:3000/_oba/mail>.

**"send_mail got no ...".** The Svelte file uses a prop that you didn't pass. If it can be missing, pass `nil`.

**A job doesn't run.** Failed jobs are in the [admin panel](admin-and-backups.md), with their error. Online, check that `oba start` runs all
three programs, or that `oba start jobs` runs somewhere.

**A job ran twice.** This can happen after a crash. Write jobs so that the second time does no harm.

## Types and the editor

**`web/oba.gen.ts` is not up to date.** Run `oba types` and commit the file.

**No suggestions while typing.** See [Your editor](editor.md#if-nothing-appears).

## Online

**The frontend is not built.** Run `oba build` before `oba start`. The generated Dockerfile does it.

**Some migrations have not run.** Run `oba migrate`, or start with `oba start --migrate`.

**Everybody was logged out.** `SECRET_KEY` changed.

**A WebSocket gets 403.** `SITE_URL` must be the address in the browser.

**The data is gone after an update.** The SQLite file wasn't on a volume. See [Going online](deploy.md#with-docker), and restore a
[backup](admin-and-backups.md#backups).

Every answer has an `x-request-id` header. Search for this id in the log to find the error behind a 500.
