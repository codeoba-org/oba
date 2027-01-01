require "oba"

Oba.app do
  describe name: "oba", description: "A full stack framework for Ruby and Svelte. The folder is the URL, pages start behind a login, and login, jobs, email, payments and an admin panel are in the box."

  # The first one runs first.
  middleware do
    use Oba::Middleware::RequestID
    use Oba::Middleware::SecureHeaders
    use Oba::Middleware::Static
    use Oba::Middleware::Log
    use Oba::Middleware::Locale
    use Oba::Middleware::Session
    use Oba::Middleware::Errors
    use Oba::Middleware::CrossOrigin
    use Oba::Middleware::MaxBody, "1 MB"
  end

  # Behind nginx, Cloudflare or another proxy, name its addresses. Otherwise every visitor
  # seems to come from the proxy.
  # trust_proxies "127.0.0.1", "10.0.0.0/8"

  search_engines true

  # GitHub allows 60 questions an hour without a token.
  schedule "every 10 minutes", CountStars
end
