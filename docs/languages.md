# Languages

One file per language in `locales/`, for both Ruby and Svelte:

```json
{
  "en": {
    "notes": {
      "title": "Your notes",
      "count": { "one": "%{count} note", "other": "%{count} notes" }
    },
    "fields": { "text": "Your note" }
  }
}
```

A language exists as soon as its file does, such as `locales/tr.json` with `"tr"` at the top.

```ruby
t("notes.title")                    # in pages, forms and jobs
I18n.t("notes.count", count: 3)     # anywhere
```

```svelte
<script lang="ts">
  import { setLocale, t } from '$oba'
</script>

<h1>{t('notes.title')}</h1>
<p>{t('notes.count', { count: 3 })}</p>
<button onclick={() => setLocale('tr')}>Türkçe</button>
```

- The visitor's own choice wins, then the browser's language, then the site's: `describe locale: "en"`.
- `getLocale()` from `$oba` is the language of the page. A file has a language only, `pt.json` and not `pt-BR.json`.
- `fields` renames fields in error messages. oba's own messages exist in English and Turkish. In another
  language they appear in English until you copy the `oba` part of [en.json](../lib/oba/locales/en.json) into your file and
  translate it. Messages of model rules come from Active Record: copy the parts you use from its
  [language files](https://github.com/svenfuchs/rails-i18n/tree/master/rails/locale).
- In Ruby, plural rules are built in for English, Turkish, German, Spanish, French, Portuguese, Japanese, Russian,
  Ukrainian and Polish. Other languages use the English rule there.
- `t` works in Svelte emails too. Jobs and their emails use the site's language. For the user's language, save it on the user
  and wrap the code in `I18n.with_locale(user.locale) { ... }`.
- All languages have the same addresses, so search engines mostly see your default language.
