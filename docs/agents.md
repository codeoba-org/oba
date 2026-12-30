# AI agents

Claude Code, Codex, Cursor and similar tools know Rails and SvelteKit well, and oba hardly at all. Without help they write controllers
and `+page.svelte` files. Skills give them the right habits.

## Add the skills

```
oba add skills
```

This writes the same three skills into `.claude/skills/`, for Claude Code, and `.agents/skills/`, for Codex and other tools
that read this folder. Commit them, so that everybody in the project has them.

| Skill | An agent uses it to |
|---|---|
| `oba` | build and change an app: pages, forms, data, jobs, tests |
| `oba-review` | look for mistakes that tests don't find, such as a page that shows somebody else's data |
| `oba-launch` | prepare an app for going online |

An agent picks the right skill by itself. In Claude Code you can also call one: `/oba-review`.

A skill is a short text file, `SKILL.md`, in an [open format](https://agentskills.io). Read them, and change them to fit your project.

## Where the details come from

The skills are short. For details they send the agent to these docs, which come with the gem and so always match your version:

```
ls "$(bundle show oba)/docs"
```

On the web, every page of these docs also exists as plain Markdown. [llms.txt](https://oba.codeoba.org/llms.txt) lists them.

## How an agent checks its work

oba's commands are made for programs, too. Without a terminal they never ask, and a failed one ends with a code other than 0.

| Command | Tells an agent |
|---|---|
| `oba routes --json` | every address, its file and who can open it |
| `oba check --json` | every mistake, with the file and what to do |
| `oba migrate status --json` | which migrations wait |
| `oba test` | if the app still works |

Ask for a test with every change. `oba check` can't know whether a page shows the right data, and only a test finds out.

## What to look at yourself

Read these lines in everything an agent writes. They decide who sees what:

- **`access`**: is `:public` really meant?
- **`show`**: may the browser have each of these fields?
- **`find`**: does the search start at `current_user`?
- **`limit`**: does a form that costs money or sends email have one?

## Newer skills

`oba add skills` never changes a file that exists. After an update of oba, delete the six folders and run it again.
