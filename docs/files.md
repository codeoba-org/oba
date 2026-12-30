# Files

`STORAGE_URL` picks the place. Your code stays the same.

```
STORAGE_URL=file://data/files
STORAGE_URL=s3://KEY:SECRET@s3.eu-central-1.amazonaws.com/bucket?region=eu-central-1
STORAGE_URL=s3://KEY:SECRET@ACCOUNT.r2.cloudflarestorage.com/bucket?region=auto
```

S3 and Cloudflare R2 need one more gem: `bundle add aws-sdk-s3`. Write special characters in the key as `%2F` and so on.

```ruby
Oba.storage.put("reports/5.pdf", content)      # text, a file or an upload
Oba.storage.get("reports/5.pdf")               # the content, or nil
Oba.storage.exists?("reports/5.pdf")
Oba.storage.delete("reports/5.pdf")
Oba.storage.url("reports/5.pdf", expires_in: 300)
```

A name has letters, numbers, `.`, `_`, `-` and `/`. Anything else is an error, so make names yourself and don't use the visitor's.

`url` makes a link that works for five minutes. Files are private: without such a link nobody can open them.
Check that the user may see the file before you make the link.

PNG, JPEG, GIF, WebP, AVIF, PDF, MP4 and MP3 open in the browser. Everything else is downloaded, because an uploaded HTML or SVG
file could otherwise run code on your site.

A complete upload form is in [Forms](forms.md#uploads).

Files on disk are in `data/files`. They are **not** part of the [database backup](admin-and-backups.md).
With more than one server, use S3 or R2.
