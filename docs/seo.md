# Search engines and link previews

Every public page needs a title, and one component writes all the tags:

```svelte
<Seo title="Pricing" description="Plans for teams of every size" image="/pricing.png" />
```

This gives the page its title, description, canonical address and the preview that chat apps and social networks show.
What you leave out comes from `describe` in `app.rb`. Images should be 1200 × 630.

| File | Where it comes from |
|---|---|
| `favicon.ico`, `icon.svg`, `apple-touch-icon.png`, `og.png` | placeholders in `public/`. **Replace them.** |
| `site.webmanifest`, `llms.txt` | written once in `public/`. Edit them. |
| `/robots.txt`, `/sitemap.xml` | made by oba. A file with the same name in `public/` wins. |

`llms.txt` describes your site to AI tools. It isn't a standard, and not every tool reads it.

## Turn it on

A new site is hidden from search engines, so that test sites don't appear in Google. When you are ready, add to `app.rb`:

```ruby
search_engines true   # only has an effect in production
```

Pages that need a login stay hidden. To hide a public page, add `search false` to its `page.rb`.

## The sitemap

Public pages with a fixed address are in it already. Add the others:

```ruby
# web/sitemap.rb
load do
  Post.published.each do |post|
    add "/posts/#{post.slug}", updated_at: post.updated_at
  end
end
```

`oba check --launch` lists what is still missing.
