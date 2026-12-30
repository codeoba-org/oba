module Oba
  # Each one is ordinary Rack middleware. The app lists them in app.rb, in the order they run.
  module Middleware
    # Gives each request an ID, used in every log line.
    class RequestID
      def initialize(app) = @app = app

      def call(env)
        env["oba.request_id"] = SecureRandom.hex(8)
        status, headers, body = @app.call(env)
        [status, headers.merge("x-request-id" => env["oba.request_id"]), body]
      end
    end

    # Logs each request and collects its queries, emails and timings for the debug page.
    class Log
      def initialize(app) = @app = app

      def call(env)
        return @app.call(env) if env["PATH_INFO"].start_with?("/build/", "/_oba")
        Trace.record(env) { @app.call(env) }
      end
    end

    # Serves the files in public/. Built files have a hash in their name, so browsers keep them for a year.
    class Static
      def initialize(app)
        @app = app
        @root = Oba.app!.path("public")
        @files = Rack::Files.new(@root)
      end

      def call(env)
        return @app.call(env) unless %w[GET HEAD].include?(env["REQUEST_METHOD"]) && file?(env["PATH_INFO"])
        status, headers, body = @files.call(env)
        forever = env["PATH_INFO"].start_with?("/build/assets/")
        headers["cache-control"] = forever ? "public, max-age=31536000, immutable" : "public, max-age=3600"
        headers["content-type"] = "text/plain; charset=utf-8" if env["PATH_INFO"].end_with?(".txt")
        headers["content-type"] = "application/manifest+json" if env["PATH_INFO"].end_with?(".webmanifest")
        [status, headers, body]
      end

      private

      def file?(path)
        return false if path == "/" || path.include?("\0") || path.split("/").any? { it.start_with?(".") && it != ".well-known" }
        file = File.expand_path(File.join(@root, URI::RFC2396_PARSER.unescape(path)))
        file.start_with?("#{@root}/") && File.file?(file) && !file.include?("/.vite/")
      rescue ArgumentError, Encoding::CompatibilityError
        false
      end
    end

    # Turns exceptions into error pages. Unexpected ones are logged and shown without details.
    class Errors
      def initialize(app) = @app = app

      def call(env)
        @app.call(env)
      rescue HTTPError => e
        answer(env, e.status, e.message, e.headers)
      rescue ActiveRecord::RecordNotFound
        answer(env, 404)
      rescue Rack::BadRequest
        answer(env, 400)
      rescue SetupError => e
        raise if Oba.test?
        Oba.log.error(e.title, details: e.details, hint: e.hint)
        development_page(env, e)
      rescue StandardError, NotImplementedError, SyntaxError, LoadError => e
        raise if Oba.test?
        Trace.current&.error = e
        Oba.log.exception(e, request_id: env["oba.request_id"])
        Oba.development? ? development_page(env, e) : answer(env, 500)
      end

      private

      def answer(env, status, message = nil, headers = {})
        request = Request.new(env)
        message ||= I18n.t("oba.status.#{status}")
        response =
          if request.wants_json?
            [status, { "content-type" => "application/json" }, [::JSON.generate({ error: message })]]
          elsif Oba.app!.router && File.exist?(Oba.app!.path("web/error.svelte"))
            begin
              Inertia.page(request, "error", { status:, message: }, status:, shared: false)
            rescue => e
              Oba.log.exception(e)
              plain(status, message)
            end
          else
            plain(status, message)
          end
        [status, response[1].merge(headers).merge("cache-control" => "no-store", "x-robots-tag" => "noindex"), response[2]]
      end

      def plain(status, message) = [status, { "content-type" => "text/plain; charset=utf-8" }, [message]]

      def development_page(env, error)
        return plain(500, "#{error.class}: #{error.message}") unless Oba.development?
        if Request.new(env).api?
          where = Oba::Log.app_frames(error).first&.then { "#{it[:file]}:#{it[:line]}" }
          details = error.is_a?(SetupError) ? [error.title, error.details, error.hint].compact.join("\n") : "#{error.class}: #{error.message}"
          return [500, { "content-type" => "application/json" }, [::JSON.generate({ error: details, where: }.compact)]]
        end
        html = View.render("error", error:, request: Request.new(env), frames: Oba::Log.app_frames(error))
        [500, { "content-type" => "text/html; charset=utf-8" }, [html]]
      end
    end

    # Headers that make browsers stricter. `policy` adds sources to the content security policy:
    #   use Oba::Middleware::SecureHeaders, policy: { "script-src" => "https://js.stripe.com" }
    class SecureHeaders
      POLICY = {
        "default-src" => "'self'", "script-src" => "'self'", "style-src" => "'self' 'unsafe-inline'",
        "img-src" => "'self' data: blob: https:", "font-src" => "'self' data:", "connect-src" => "'self'",
        "object-src" => "'none'", "base-uri" => "'self'", "frame-ancestors" => "'none'", "form-action" => "'self'"
      }.freeze

      def initialize(app, policy: {})
        @app = app
        rules = POLICY.merge(policy) { |_, ours, theirs| "#{ours} #{theirs}" }
        if (vite = Assets.vite)
          rules["script-src"] += " 'unsafe-inline' #{vite}"
          rules["connect-src"] += " #{vite} #{vite.sub("http", "ws")}"
          %w[style-src img-src font-src].each { rules[it] += " #{vite}" }
        end
        @headers = {
          "content-security-policy" => rules.map { |name, value| "#{name} #{value}" }.join("; "),
          "x-content-type-options" => "nosniff",
          "x-frame-options" => "DENY",
          "referrer-policy" => "strict-origin-when-cross-origin",
          "permissions-policy" => "camera=(), microphone=(), geolocation=()"
        }
        @headers["strict-transport-security"] = "max-age=31536000" if Oba.site.url.start_with?("https://")
      end

      def call(env)
        status, headers, body = @app.call(env)
        [status, @headers.merge(headers), body]
      end
    end

    # The largest request body, unless a route with file fields allows more.
    class MaxBody
      def initialize(app, size = "1 MB")
        @app = app
        @size = Oba.bytes(size)
      end

      def call(env)
        env["oba.max_body"] = @size
        @app.call(env)
      end
    end

    # Blocks forms sent from other websites. Browsers add Sec-Fetch-Site or Origin to such requests, and
    # pages can't change those headers. Requests without both don't come from a browser form.
    # The API is skipped because it never accepts cookies.
    class CrossOrigin
      def initialize(app) = @app = app

      def call(env)
        raise HTTPError.new(403) unless safe?(env)
        @app.call(env)
      end

      private

      def safe?(env)
        return true if %w[GET HEAD OPTIONS].include?(env["REQUEST_METHOD"]) || Request.new(env).api?
        site = env["HTTP_SEC_FETCH_SITE"]
        return %w[same-origin none].include?(site) if site
        origin = env["HTTP_ORIGIN"]
        return true if origin.nil?
        origin == Oba.site.url || origin.sub(%r{\Ahttps?://}, "") == env["HTTP_HOST"]
      end
    end

    # A small encrypted cookie for flash messages and login. Logins themselves live in the database.
    class Session
      def initialize(app)
        secure = Oba.site.url.start_with?("https://")
        @app = Rack::Session::Cookie.new(app, key: "oba_session", secrets: [Oba.settings.secret_key],
          same_site: :lax, httponly: true, secure:, expire_after: Auth::LIFETIME)
      end

      def call(env)
        env["rack.url_scheme"] = "https" if Oba.site.url.start_with?("https://") && Oba.production?
        @app.call(env)
      end
    end

    # The language: the visitor's choice (cookie `locale`), then the browser's, then the app's.
    class Locale
      def initialize(app) = @app = app

      def call(env)
        known = I18n.available_locales.map(&:to_s)
        wanted = [Request.new(env).cookies["locale"], *env["HTTP_ACCEPT_LANGUAGE"].to_s.split(",").map { it[/\A\s*([a-zA-Z]+)/, 1]&.downcase }]
        locale = (wanted.find { known.include?(it) } || I18n.default_locale).to_sym
        I18n.with_locale(locale) { @app.call(env) }
      end
    end

    # Lets named websites call the API from the browser. Off unless added:
    #   use Oba::Middleware::CORS, "https://app.example.com"
    class CORS
      def initialize(app, *origins)
        @app = app
        @origins = origins
      end

      def call(env)
        origin = env["HTTP_ORIGIN"]
        return @app.call(env) unless @origins.include?(origin) && Request.new(env).api?
        allow = { "access-control-allow-origin" => origin, "vary" => "Origin" }
        if env["REQUEST_METHOD"] == "OPTIONS"
          return [204, allow.merge("access-control-allow-methods" => "GET, POST, PUT, PATCH, DELETE",
            "access-control-allow-headers" => "authorization, content-type", "access-control-max-age" => "7200"), []]
        end
        status, headers, body = @app.call(env)
        [status, headers.merge(allow), body]
      end
    end

    DEFAULT = [RequestID, SecureHeaders, Static, Log, Locale, Session, Errors, CrossOrigin, MaxBody].freeze
  end
end
