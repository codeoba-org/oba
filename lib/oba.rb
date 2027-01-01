require "json"
require "logger"
require "securerandom"
require "openssl"
require "digest"
require "base64"
require "fileutils"
require "uri"
require "tmpdir"
require "rack"
require "rack/session"
require "zeitwerk"
require "i18n"
require "active_support"
require "active_support/core_ext/object/blank" # present? and blank?
require "active_support/core_ext/string/inflections" # "note".pluralize
require "marcel"
require "erubi"

# oba is a full stack framework for Ruby and Svelte. Start reading at oba/app.rb.
module Oba
  # Good enough to catch typing mistakes. Only an email sent to the address proves that it works.
  EMAIL = /\A[^@\s]+@[^@\s.]+(\.[^@\s.]+)+\z/

  # A mistake in how the app is written or configured. The command line shows it without a backtrace.
  class SetupError < StandardError
    attr_reader :title, :hint

    def initialize(title, details = nil, hint: nil)
      @title = title
      @hint = hint
      super([title, details, hint].compact.join("\n\n"))
      @details = details
    end

    attr_reader :details
  end

  # Raised to answer a request with an error status.
  class HTTPError < StandardError
    attr_reader :status, :headers

    def initialize(status, message = nil, headers: {})
      @status = status
      @headers = headers
      super(message || I18n.t("oba.status.#{status}", default: Rack::Utils::HTTP_STATUS_CODES[status].to_s))
    end
  end

  class << self
    attr_reader :current

    # Defines the app. Called once, in app.rb.
    def app(root: nil, &block)
      return @current unless block
      root ||= File.dirname(File.expand_path(caller_locations(1, 1).first.path))
      @current = App.new(root, &block)
    end

    def app! = @current || raise(SetupError.new("There is no oba app here", hint: "Run this inside an app folder, or create one with: oba new myapp"))
    def reset! = @current = nil

    def env = ENV.fetch("OBA_ENV", "development")
    def development? = env == "development"
    def test? = env == "test"
    def production? = env == "production"

    def root = app!.root
    def settings = app!.settings
    def site = app!.site
    def sql(text, *values) = Database.sql(text, *values)
    def send_mail(...) = Mail.deliver(...)
    def cache = @cache ||= Cache.new
    def storage = @storage ||= Storage.open(settings.storage_url)
    def log = @log ||= Log.new

    # An absolute URL on this site, built from the configured address and never from the request.
    def url(path = "/") = "#{site.url}#{path}"

    # "5 MB" -> 5242880
    def bytes(size)
      return size if size.is_a?(Integer)
      number, unit = size.to_s.match(/\A(\d+)\s*(KB|MB|GB)\z/i)&.captures
      raise ArgumentError, "#{size.inspect} is not a size. Write it like \"5 MB\"." unless number
      number.to_i * { "KB" => 1024, "MB" => 1024**2, "GB" => 1024**3 }.fetch(unit.upcase)
    end

    # Signs short values, such as file links, so they can't be changed by the user.
    def sign(text, purpose:) = OpenSSL::HMAC.hexdigest("SHA256", settings.secret_key, "#{purpose}:#{text}")
    def signed?(text, signature, purpose:) = Rack::Utils.secure_compare(sign(text, purpose:), signature.to_s)
  end

  autoload :VERSION, "oba/version"
  autoload :App, "oba/app"
  autoload :Fields, "oba/fields"
  autoload :Upload, "oba/fields"
  autoload :Router, "oba/router"
  autoload :Request, "oba/request"
  autoload :Handler, "oba/handler"
  autoload :Invalid, "oba/handler"
  autoload :Helpers, "oba/handler"
  autoload :Page, "oba/handler"
  autoload :Action, "oba/handler"
  autoload :JSON, "oba/handler"
  autoload :Endpoint, "oba/handler"
  autoload :Shared, "oba/handler"
  autoload :RouteFile, "oba/route_file"
  autoload :Show, "oba/show"
  autoload :Access, "oba/access"
  autoload :Inertia, "oba/inertia"
  autoload :Assets, "oba/inertia"
  autoload :HTML, "oba/inertia"
  autoload :SSR, "oba/ssr"
  autoload :Types, "oba/types"
  autoload :Sitemap, "oba/seo"
  autoload :SEO, "oba/seo"
  autoload :Middleware, "oba/middleware"
  autoload :Log, "oba/log"
  autoload :Trace, "oba/log"
  autoload :Debug, "oba/debug"
  autoload :DebugAPI, "oba/debug_api"
  autoload :Database, "oba/database"
  autoload :Auth, "oba/auth"
  autoload :Login, "oba/login"
  autoload :RateLimit, "oba/rate_limit"
  autoload :Job, "oba/jobs"
  autoload :Jobs, "oba/jobs"
  autoload :Mail, "oba/mail"
  autoload :Cache, "oba/cache"
  autoload :Storage, "oba/storage"
  autoload :Pagination, "oba/pagination"
  autoload :Backup, "oba/backup"
  autoload :Admin, "oba/admin"
  autoload :Live, "oba/live"
  autoload :LiveStream, "oba/live"
  autoload :WebSocket, "oba/ws"
  autoload :Check, "oba/check"
  autoload :Test, "oba/test"
  autoload :View, "oba/view"
  autoload :Redis, "oba/redis"
  autoload :Payments, "oba/payments"
  autoload :AI, "oba/ai"
  autoload :MCP, "oba/mcp"
  autoload :OAuth, "oba/oauth"
  autoload :CLI, "oba/cli"
end
