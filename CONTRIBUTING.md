# Working on oba

You need Ruby 3.4 or later and Node 22 or later.

```
bundle install
bundle exec rake
```

The tests use SQLite in memory. To run them on other servers, set `DATABASE_URL` to a Postgres database whose name ends in `_test`
(**it is emptied**), `REDIS_URL` to a Redis server that holds nothing else, or `S3_TEST_URL` to an S3 server.

`DOCS_TEST=1 bundle exec rake` also builds an app from the examples in `docs/`. It is slower, because it installs packages. Run it when
you change the docs, the templates or the Svelte part.

| Folder | Holds |
|---|---|
| `lib/`, `client/`, `templates/` | the framework, its Svelte part, and what `oba new` writes |
| `docs/` | the docs, also shown on the website |
| `skills/` | what `oba add skills` writes |
| `site/` | [oba.codeoba.org](https://oba.codeoba.org), an oba app. Its [README](site/README.md) says how to run it |
| `brand/` | the logo, and the script that draws it |

## Before you change something

- Read the philosophy at the top of [ARCHITECTURE.md](ARCHITECTURE.md). A feature that saves time but is hard to understand doesn't go in.
  For anything big, open an issue first.
- Every change of behavior needs a test, and a change in `docs/`.
- An example in the docs whose first line names a file, such as `# web/notes/page.rb`, is tested. Write it so that it runs.
- A new word in route files, jobs or tests also belongs in `lib/ruby_lsp/oba/words.rb`. A test reminds you.
- Docs and messages use short sentences and simple words.
