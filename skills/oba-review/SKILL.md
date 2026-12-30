---
name: oba-review
description: Review an app made with oba (Ruby and Svelte) for the mistakes that `oba check` and tests don't find - pages that show another user's data, fields that should not reach the browser, unlimited forms, unsafe webhooks, jobs that break when they run twice. Use when asked to review, audit or check the security of oba code, or before merging changes to files in web/, api/, jobs/, ai/ or models/.
---

# Reviewing an oba app

oba closes most doors by itself: routes need a login, unlisted input is dropped, unlisted fields aren't sent, and forms from
other sites are refused. Look for the places where the code opens a door, and for what oba can't know.

## Start

```
bundle exec oba routes --json
bundle exec oba check --json
```

If you review a change, read the changed files whole. Route files are short, and the `access` line is what matters most.
The meaning of every word is in `$(bundle show oba)/docs`.

## Look for

**Who can open it** (`web/`, `api/`)

- `access :public` on anything that reads or changes a user's data
- pages for staff without `access role: "admin"`
- changing a password, an email or deleting an account without `access :recent`
- `mount` in `app.rb`: oba doesn't check access there

**Whose data it is**

- `Note.find(params.id)`, `Note.where(...)` or `sql(...)` in a file with `current_user`. It must start at the user, such as `current_user.notes`,
  or at something the user is allowed to see
- ids that come from `input`, such as `input.project_id`, and are saved without checking that the user may use them
- in `listen`, a channel made from `params` without checking that the user belongs to it
- `Oba.storage.url(key)` for a file whose owner isn't checked

**What the browser gets**

- `show` with columns that the page doesn't use, above all emails of others, tokens and notes for staff
- methods with a type, such as `summary: :string`, that put private values into a text
- `{@html ...}` in Svelte with text that a user wrote

**What comes in**

- text without `max`, lists without `max`, `file` without `types`
- a price, a role or a user id that is taken from `input`
- `redirect ..., away: true` with an address from the visitor
- `receive` in a WebSocket: this data isn't checked by oba
- `kind :raw` without a signature check that uses `Rack::Utils.secure_compare`

**What it can cost**

- no `limit` on forms that send email, call an AI or check a secret
- AI routes that are public
- AI answers used without looking at `answer.finish`
- AI tools that can reach more than the current user may see

**What breaks later**

- jobs that do harm when they run twice, such as sending money or adding a row without a check
- records passed to a job instead of ids
- several changes that belong together without `transaction do`, or `invalid` after a change without one: the change stays
- a job or a live message for new data that is created outside the `transaction` that saves it
- something bought that is handed out on the success page instead of in the webhook's `paid`
- `save`, `update` or `create` without `!`, whose failure nobody notices
- a query for each row: `includes` is missing
- a visitor's data in a module variable of a `.svelte.ts` file, which all visitors share on the server
- a migration changed after it has run online

**Tests**

- private data without a test that another user gets 404

## Report

Try to prove each finding: write a failing test, or give the exact request and what it answers. Leave out what you can't explain
with a concrete case, and matters of taste.

List the worst first. For each one: the file and line, what can happen, and the smallest fix. If you find nothing, say so, and
say what you looked at.
