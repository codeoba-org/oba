# Going online

## Before

```
oba check --launch
```

It lists what is left, such as placeholder images and the description. On the server it also looks at `SITE_URL`, email and backups:

```
docker compose exec app bundle exec oba check --launch
```

## With Docker

`oba new` wrote a `Dockerfile` and a `compose.yaml`. On the server, copy `.env.example` to `.env.production`, fill it in
and start:

```
docker compose up -d --build
```

- Make `SECRET_KEY` with `ruby -rsecurerandom -e "puts SecureRandom.hex(64)"`.
- The app listens on port 3000 and doesn't do HTTPS. Put Caddy, nginx or your host's proxy in front of it, and name it
  in [`trust_proxies`](settings.md#behind-a-proxy).
- **The `data` volume holds the SQLite database and uploaded files.** If you delete it, they are gone.
- Waiting migrations run at each start.
- `stop_grace_period` in `compose.yaml` gives jobs time to finish. Without it, Docker waits only 10 seconds.
- With Postgres, also set `POSTGRES_PASSWORD` in a file called `.env` beside `compose.yaml`.

While oba isn't on RubyGems, `compose.yaml` takes it from the folder on your computer, so build the image there.

## Without Docker

The server needs Ruby 3.4, Node 22 and your files.

```
bundle install && npm ci
oba build
oba start --migrate
```

Set `SITE_URL`, `SECRET_KEY`, `DATABASE_URL`, `SMTP_URL` and `MAIL_FROM` first. oba stops if `SECRET_KEY` or a needed `DATABASE_URL` is
missing. It starts without the others, but then links go to `localhost` and emails fail.

## What runs

`oba start` runs three programs and starts them again if they crash:

| Program | Does |
|---|---|
| web | answers requests (Puma) |
| ssr | draws the Svelte pages and emails (Node). Only reachable from the same machine |
| jobs | runs jobs and schedules |

`/up` answers `ok` while the web server runs. Use it for health checks.

When it is told to stop, oba finishes running requests and gives jobs 25 seconds. Jobs that aren't done start again later.

## When it gets busy

1. Raise `OBA_WORKERS` to the number of processor cores. Each one needs its own memory.
2. Run jobs apart: `oba start web` and `oba start jobs`.
3. For several servers, use Postgres, S3 or R2 for files, and Redis.

With SQLite, everything stays on one server.
