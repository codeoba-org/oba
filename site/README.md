# oba.codeoba.org

The website of oba, made with oba. It shows the files of `../docs`, so a change there is a change here.

```
bundle install && npm install
bundle exec oba dev          # http://localhost:3000
bundle exec oba check && bundle exec oba test --ssr
```

| File | Holds |
|---|---|
| `models/doc.rb` | reads the docs, turns them into HTML, and searches them. **A new page needs a place in `GROUPS`** and a line in `public/llms.txt`. A test reminds you |
| `models/camp.rb` | the example app and the list of features on the home page |
| `jobs/count_stars.rb` | asks GitHub for the stars in the header, every 10 minutes |
| `web/Camp.svelte` | the tents. Their doors follow the rules of `../lib/oba/access.rb` |
| `web/art.ts`, `public/hills.svg`, the icons and `og.png` | made by `uv run ../brand/build.py` |

## Going online

```
cp .env.example .env.production     # and fill it in
docker compose up -d --build
```

The image takes oba from the folder above, so build it inside the whole repository. The app listens on port 3000 and needs a proxy with HTTPS in
front of it. Name that proxy with `trust_proxies` in `app.rb`.
