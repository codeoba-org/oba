# Commands

| Command | Does |
|---|---|
| `oba new` | asks what you want to build, and creates it |
| `oba new NAME` | creates a website |
| `oba new NAME --api` | creates an [API](api.md#an-app-with-only-an-api) without pages |
| `oba dev` | runs it on your computer and reloads changes |
| `oba routes` | lists every URL, its file and who can open it |
| `oba add page blog/_slug` | a page and its test |
| `oba add api notes` | a JSON address and its test. It asks for the method, or takes `--method post` |
| `oba add model post` | a model and its migration |
| `oba add job clean_up`, `oba add mail invoice` | a job, a Svelte email |
| `oba add migration add_color_to_notes` | a migration, like `oba migrate new` |
| `oba add stripe`, `oba add polar`, `oba add ai` | ready-made files for [payments](payments.md) and [AI](ai.md) |
| `oba add mcp` | an [MCP server](mcp.md), for programs such as Claude Code |
| `oba add skills` | [skills](agents.md) for Claude Code, Codex and other AI agents |
| `oba migrate` | runs waiting migrations. Also `new NAME`, `status` and `undo` |
| `oba console` | Ruby with your app loaded |
| `oba types` | writes `web/oba.gen.ts` again. `oba dev` does this for you |
| `oba test` | runs the tests |
| `oba check` | finds mistakes |
| `oba check --launch` | also lists what to do before going online |
| `oba build` | makes the files for production |
| `oba start` | runs the app for production. `oba start web` and `oba start jobs` run [one part](deploy.md#when-it-gets-busy) |
| `oba backup` | copies the database. Also `list` and `restore` |
| `oba admin EMAIL` | makes someone an [admin](admin-and-backups.md), and creates the user if you agree |

Leave something out, and oba asks for it: `oba new`, `oba add` and `oba admin` work without anything behind them.
In a question, the arrow keys move, Space marks, Enter takes the answer and Esc stops.

`oba help COMMAND` shows the options. `--verbose` shows every detail.

While `oba dev` runs, press `o` to open the site, `r` to restart, `t` to test, `c` to check and `q` to quit.

What `oba add` writes is yours. It never changes a file that exists.

## In scripts

Without a terminal, oba never asks. Give the answers as options:

```
oba new myapp --yes --name "My App" --database postgres --login password,google
```

`--yes` uses the default for the rest. `oba routes`, `oba check` and `oba migrate status` can print `--json`.
A failed command ends with a code other than 0.
