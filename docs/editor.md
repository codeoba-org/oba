# Suggestions in your editor

oba's words, such as `access`, `limit` and `input do`, are suggested while you type. Hover over one to read what it does.

You need [ruby-lsp](https://shopify.github.io/ruby-lsp/). oba's part comes with the gem and is found automatically:

- **VS Code:** install the extension "Ruby LSP".
- **Neovim:** turn on the server `ruby_lsp`. `K` shows the explanation.
- **Others:** any editor that can use `ruby-lsp`.

Open the app's own folder, not a folder above it. The first start takes a while, because `ruby-lsp` prepares its gems.

| You type | You get |
|---|---|
| `acc` in a page | `access`, and then its values |
| `access :` and a letter | `:public`, `:user`, `:guest`, `:verified`, `:recent` |
| `limit 5, p` | `per:` |
| `s` inside `input do` | `string` |
| `input.` inside `run do` | the fields of this file's `input do` |
| `params.` in `web/notes/_id/page.rb` | `id` |

The list depends on the file: a page has `load`, a form has `run`, and a test has `assert_redirect`.
Columns of your models aren't suggested.

## If nothing appears

1. Run `bundle install` in the app, and restart the editor.
2. Look for `oba` in `.ruby-lsp/Gemfile.lock`. If the folder is broken, delete `.ruby-lsp`; it is made again.
3. In Neovim, `:checkhealth vim.lsp` shows if `ruby_lsp` runs.
