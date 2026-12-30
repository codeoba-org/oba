# Admin and backups

## Admin panel

```ruby
admin at: "/admin" do      # in app.rb
  table User, show: [:email, :role, :created_at], edit: [:email, :role], search: [:email]
  table Note, show: [:text, :user_id, :created_at], edit: [:text], search: [:text]
  table Post, show: [:title, :published_at], edit: [:slug, :title, :text, :published_at], search: [:title]
end
```

- `show` lists the columns to see, `edit` the ones to change, and `search` where to search. Without `edit`, nobody can
  change or create records, but they can delete them. Columns you don't name never appear.
- **Records link to each other.** `:user_id` shows the email of the user, and the page of a user shows how many notes
  they have. This works when the model has `belongs_to :user`.
- **Fixed choices become a list.** Add `validates :role, inclusion: { in: %w[user admin] }` to the model. Other rules of the
  model count here too, and their messages appear beside the field.
- The first page shows how much is new this week, failed jobs, which you can run again, and the newest backup.
- The page of a user has a button that logs them out everywhere, for example after a stolen phone.
- Admins can't delete themselves or remove their own role, so at least one always stays.
- Times are UTC.
- Changes are written to the log with the admin's id.

### Make an admin

```
oba admin you@example.com
```

If nobody has this email yet, oba offers to create the user. If the user has no password and the app uses passwords, it
makes one and shows it once.

People log in with the login page of your app. An app without one, such as an [API](api.md#an-app-with-only-an-api),
gets a login page at `/admin/login`.

### Your own admin pages

For anything more, write a normal page with `access role: "admin"`.

## Backups

```ruby
schedule "every day at 03:00 UTC", Oba::Backup::Daily   # in app.rb
```

```
BACKUP_URL=s3://KEY:SECRET@ACCOUNT.r2.cloudflarestorage.com/backups?region=auto
```

- Use a **private** bucket with its own key. A backup contains everything about your users, and isn't encrypted by oba.
- Without `BACKUP_URL`, copies go to `data/backups` on the same disk. They are lost together with the server.
- oba keeps one copy for each of the last 7 days and the last 4 weeks.
- If a backup fails, every admin gets an email.
- Postgres needs `pg_dump`, at least as new as the server. The generated Dockerfile installs one, so check that it
  matches your server's version.
- Files from [storage](files.md) are not included.

```
oba backup              # make one now
oba backup list
oba backup restore 2026-06-01-030000.db.gz data/restored.db     # SQLite: a new file
oba backup restore 2026-06-01-030000.dump.gz myapp_restored     # Postgres: a new database
```

A restore never touches the current database. Look at the new one, then point `DATABASE_URL` at it and restart.

**Try a restore before you launch.** A backup that was never restored is only a hope.
