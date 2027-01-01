---
name: oba-launch
description: Prepare an app made with oba (Ruby and Svelte) for production and put it online - Docker or a plain server, environment variables, the proxy, email, backups, search engines and live payments. Use when asked to deploy, launch, publish or go online with an oba app, or when a deployed oba app doesn't start or behaves differently from development.
---

# Putting an oba app online

Read `$(bundle show oba)/docs/deploy.md` and `settings.md` first. They match the installed version.

Ask before you do anything that costs money, changes DNS, or touches a server or database that is already in use.
Never print secrets, and never commit `.env` or `.env.production`.

## 1. The app is ready

```
bundle exec oba check --launch
bundle exec oba test --ssr
```

`--launch` lists placeholders, and with `OBA_ENV=production` on the server also missing settings, and `--ssr` draws every page with Node, like online. Both must pass. Don't
replace a placeholder image or description with something invented: ask for the real one.

## 2. The settings

| Variable | Watch out for |
|---|---|
| `SITE_URL` | the exact public address with `https://`. Links in emails, the login cookie and WebSockets depend on it |
| `SECRET_KEY` | at least 64 characters, made with `ruby -rsecurerandom -e "puts SecureRandom.hex(64)"`. Changing it logs everybody out |
| `DATABASE_URL` | SQLite needs a volume. Several servers need Postgres |
| `SMTP_URL`, `MAIL_FROM` | special characters in the password as `%40` and so on |
| `BACKUP_URL` | a private bucket with its own key |

In `app.rb`:

- `trust_proxies` with the address of the proxy. Without it all visitors share one rate limit. Never trust every address.
- `schedule "every day at 03:00 UTC", Oba::Backup::Daily`
- `search_engines true`, but only on the real site and not on a test site

## 3. Start it

With Docker, fill in `.env.production` from `.env.example`, then `docker compose up -d --build`. Without Docker:

```
bundle install && npm ci
bundle exec oba build
bundle exec oba start --migrate
```

The app speaks HTTP on port 3000. Caddy, nginx or the host's proxy adds HTTPS. For live updates the proxy must not hold back
answers or cut long connections.

## 4. Look at it

- `curl -i https://SITE/up` answers `ok`
- the home page has its text in the HTML: `curl -s https://SITE/ | grep "<h1"`. If not, Node isn't running
- sign up with a real address: the email arrives, and its link has the right address
- `oba admin you@example.com`, then open the admin panel
- `/robots.txt` and `/sitemap.xml` show the public address
- restart the container: the data is still there

## 5. Backups and payments

- Run `oba backup`, then **restore it** into a new file or database and look at it. A restore never touches the current one.
- Files from uploads are not in the backup.
- With Polar, set `POLAR_SERVER=production`. It has separate products, a separate token and its own webhook, too.
- Stripe has separate live products, a live restricted key and its own webhook. The list of events is in `payments.md`. Without the webhook, people pay and
  get nothing.

## If it doesn't start

oba names every missing setting in one message. The log is JSON: look for `"error"`, and use the `x-request-id` header of an
answer to find its line. More in `problems.md`.

At the end, say what you checked, what you didn't, and what is left for a person to do.
