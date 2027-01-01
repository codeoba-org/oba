require "concurrent"

module Oba
  # The app: its settings, middleware, database and routes. `Oba.app do ... end` in app.rb runs
  # against this object, so every public method in the first half can be used there.
  class App
    Site = Struct.new(:name, :description, :url, :locale)
    FOLDERS = %w[models jobs ai].freeze

    attr_reader :root, :site, :settings, :router, :loader, :schedules, :logins, :login_providers, :mounts, :login_path, :trusted_proxies

    def initialize(root, &block)
      @root = File.realpath(root)
      @schedules = []
      @logins = []
      @login_providers = {}
      @mounts = {}
      @middleware = nil
      @login_path = "/login"
      @trusted_proxies = []
      @ssr = true
      @search_engines = false
      @lock = Concurrent::ReadWriteLock.new
      @extra_settings = nil
      load_env_file
      @site = Site.new("My App", "", ENV.fetch("SITE_URL", "http://localhost:3000").chomp("/"), :en)
      load_locales
      setup_loader
      instance_eval(&block)
      read_settings
    end

    # --- used in app.rb ---

    # The site's name and description, used for page tags, emails and the web manifest.
    def describe(name: nil, description: nil, locale: nil)
      @site.name = name if name
      @site.description = description if description
      @site.locale = locale.to_sym if locale
      I18n.default_locale = @site.locale
    end

    # Extra settings, read from environment variables: `string :api_key` reads API_KEY.
    def settings(&block)
      return @settings || read_settings unless block
      @extra_settings = Fields.new(&block)
    end

    # The login methods this app uses: :password, :magic_link, :google and :github.
    # Other services need an adapter: login :password, okta: Oba::Login::OpenID.new("Okta", issuer: "https://example.okta.com")
    def login(*methods, path: "/login", **adapters)
      unknown = methods - Auth::METHODS - Login::BUILT_IN.keys
      raise SetupError.new("Unknown login method: #{unknown.join(", ")}", hint: "Use #{(Auth::METHODS + Login::BUILT_IN.keys).map(&:inspect).join(", ")}, or give it an adapter.") if unknown.any?
      wrong = adapters.keys.find { !it.match?(/\A[a-z][a-z0-9_]*\z/) }
      raise SetupError.new("#{wrong} can't be the name of a login", hint: "Use a-z, 0-9 and _, such as okta.") if wrong
      built_in = Login::BUILT_IN.slice(*methods).transform_values(&:call)
      @login_providers = built_in.merge(adapters).to_h { |name, provider| [name, provider.named(name)] }
      @logins = methods | adapters.keys
      @login_path = path
    end

    # Runs a job on a schedule: schedule "every day at 03:00 Europe/Istanbul", CleanUp
    def schedule(time, job, *args)
      cron = Jobs.parse_schedule(time)
      @schedules << { name: "#{job.name}(#{args.join(", ")})", time:, cron:, job: job.name, args: }
    end

    # Who takes the money, and the plans with their prices there: payments :stripe, plans: { pro: "price_123" }
    # Instead of :stripe or :polar, it can be an adapter of your own.
    def payments(provider, plans: {}, pricing: "/pricing")
      if provider.is_a?(Symbol) && !Payments::BUILT_IN.key?(provider)
        raise SetupError.new("Unknown payment provider: #{provider}", hint: "Use #{Payments::BUILT_IN.keys.map(&:inspect).join(", ")}, or an adapter of your own.")
      end
      @payments = { provider:, plans:, pricing: }
    end

    # Puts another Rack app at a path. oba can't check its access rules.
    def mount(path, rack_app) = @mounts[path.chomp("/")] = rack_app

    # The admin panel. The block runs later, when the models are available.
    def admin(at: "/admin", &block) = @mounts[at.chomp("/")] = Admin.new(at.chomp("/"), &block)

    # The middleware, in order. The first one runs first.
    def middleware(&block)
      @middleware = []
      instance_eval(&block)
    end

    def use(klass, *args, **options)
      raise SetupError.new("`use` belongs inside the `middleware do ... end` block") unless @middleware
      @middleware << [klass, args, options]
    end

    # Addresses of proxies, such as nginx or Cloudflare, whose X-Forwarded-* headers are believed.
    def trust_proxies(*addresses) = @trusted_proxies = addresses.flat_map { it.split(",") }.map { IPAddr.new(it.strip) }

    def ssr(value) = @ssr = value
    def search_engines(value) = @search_engines = value

    # --- used by oba ---

    def ssr? = @ssr
    def payment_options = @payments || raise(SetupError.new("This app has no payments", hint: 'Add to app.rb: payments :stripe, plans: { pro: "price_123" }'))
    def search_engines? = @search_engines && Oba.production?
    def middleware_list = @middleware || Middleware::DEFAULT.map { [it, [], {}] }
    def path(*parts) = File.join(@root, *parts)
    def connect = @connected ||= Database.connect(@settings.database_url, root: @root)
    def db? = !@settings.database_url.nil?
    def mails? = Dir.exist?(path("mail")) && Dir[path("mail/**/*.svelte")].any?
    # Apps made with `oba new --api` have no pages. Their emails are Svelte files too.
    def website? = Dir[path("web/**/*.svelte")].any?
    def svelte? = website? || mails?
    def login_page? = @router.match(@login_path)&.routes&.key?("GET")
    def admin_path = @mounts.key(@mounts.values.grep(Admin).first)
    def user_model? = File.exist?(path("models/user.rb"))

    def boot
      return self if @booted
      connect if db?
      @router = Router.new(self)
      @router.check!
      Types.write(self) if Oba.development?
      @stack = build_stack
      @booted = true
      self
    end

    def call(env)
      boot unless @booted
      return @stack.call(env) unless Oba.development?
      reload_if_changed
      @lock.with_read_lock { @stack.call(env) }
    end

    # One request inside another, for the debug page. It doesn't lock again, because the outer request already has.
    def answer(env) = @stack.call(env)

    # Runs a block with the newest code. Used for jobs in development, which wait while the code is broken.
    def with_current_code(&)
      reload_if_changed
      @lock.with_read_lock(&) unless @broken
    end

    # Loads every file, so mistakes appear now and not on the first request.
    def load_everything
      @loader.eager_load(force: true)
    rescue Zeitwerk::NameError => e
      raise SetupError.new("A class name doesn't match its file", e.message, hint: "models/order_item.rb must define OrderItem.")
    end

    def reload
      @loader.reload
      Database.forget_columns if db?
      @router = Router.new(self)
      @router.check!
      Types.write(self)
      load_locales
    end

    # Files whose change needs a new start, because they are read only once.
    def boot_files = %w[app.rb .env Gemfile.lock].map { path(it) }.select { File.exist?(it) }

    private

    def load_env_file
      file = path(".env")
      return if Oba.production? || Oba.test? || !File.exist?(file)
      File.foreach(file) do |line|
        name, value = line.strip.split("=", 2)
        next if name.nil? || value.nil? || name.start_with?("#")
        ENV[name.strip] ||= value.strip.delete_prefix('"').delete_suffix('"')
      end
    end

    def read_settings
      builtin = Fields.new do
        string :site_url, default: "http://localhost:3000"
        string :secret_key, optional: true
        string :database_url, optional: true
        string :smtp_url, optional: true
        string :mail_from, optional: true
        string :storage_url, default: "file://data/files"
        string :backup_url, optional: true
        string :redis_url, optional: true
        string :stripe_secret_key, optional: true
        string :stripe_webhook_secret, optional: true
        string :polar_access_token, optional: true
        string :polar_webhook_secret, optional: true
        string :polar_server, default: "sandbox", in: %w[sandbox production]
        string :anthropic_api_key, optional: true
        string :openai_api_key, optional: true
      end
      providers = @login_providers.keys
      keys = Fields.new { providers.each { |name| string :"#{name}_client_id", optional: true; string :"#{name}_client_secret", optional: true } }
      fields = [builtin, keys, @extra_settings].compact
      problems = []
      data = fields.each_with_object({}) do |list, all|
        input = list.names.to_h { |name| [name.to_s, ENV[name.to_s.upcase]] }.compact
        values, errors = list.parse(input)
        problems.concat(errors.map { |name, _| "#{name.to_s.upcase} #{input[name.to_s] ? "is not valid" : "is missing"}" })
        list.names.each { |name| all[name] = values[name] }
      end
      if data[:secret_key].to_s.length < 64
        problems << "SECRET_KEY #{data[:secret_key] ? "must have at least 64 characters" : "is missing"}" if Oba.production?
        # Good enough on one computer: the same for every process, and never used in production.
        data[:secret_key] = Digest::SHA512.hexdigest("oba development #{@root}")
      end
      @login_providers.each do |name, provider|
        next if !Oba.production? || (data[:"#{name}_client_id"] && data[:"#{name}_client_secret"])
        problems << "#{name.upcase}_CLIENT_ID and #{name.upcase}_CLIENT_SECRET are needed for #{provider.title} login"
      end
      if problems.any? && !ENV["OBA_BUILD"] # building needs no secrets
        raise SetupError.new("Some settings are missing or wrong", problems.join("\n"), hint: "Set them as environment variables, or in .env during development.")
      end
      @site.url = data[:site_url].chomp("/")
      @settings = Settings.new(data)
    end

    # Reads like an object: settings.secret_key. Never prints its values.
    class Settings
      def initialize(data)
        @data = data
        data.each_key { |name| define_singleton_method(name) { @data[name] } }
      end

      def inspect = "#<settings #{@data.keys.join(", ")}>"
    end

    def setup_loader
      @loader = Zeitwerk::Loader.new
      FOLDERS.each { |folder| @loader.push_dir(path(folder)) if Dir.exist?(path(folder)) }
      @loader.enable_reloading if Oba.development?
      @loader.setup
    end

    def load_locales
      # Active Record brings its own messages, such as "can't be blank".
      theirs = I18n.load_path.grep(%r{/active(record|model|support)-})
      I18n.load_path = theirs + Dir[File.join(__dir__, "locales/*.json")] + Dir[path("locales/*.json")]
      I18n::Backend::Simple.include(I18n::Backend::Pluralization) unless I18n::Backend::Simple.include?(I18n::Backend::Pluralization)
      # A text that a language doesn't have is shown in English.
      I18n::Backend::Simple.include(I18n::Backend::Fallbacks) unless I18n::Backend::Simple.include?(I18n::Backend::Fallbacks)
      I18n.fallbacks = I18n::Locale::Fallbacks.new(:en)
      I18n.available_locales = (["en"] + Dir[path("locales/*.json")].map { File.basename(it, ".json") }).uniq.map(&:to_sym)
      I18n.default_locale = @site.locale if I18n.available_locales.include?(@site.locale)
      I18n.reload!
      I18n.available_locales.each do |locale|
        I18n.backend.store_translations(locale, i18n: { plural: { rule: PLURALS.fetch(locale, PLURALS[:en]) } })
      end
    end

    # The same rules the browser gets from Intl.PluralRules, for whole numbers.
    PLURALS = Hash.new(->(n) { n == 1 ? :one : :other }).merge(
      en: ->(n) { n == 1 ? :one : :other },
      tr: ->(n) { n == 1 ? :one : :other },
      de: ->(n) { n == 1 ? :one : :other },
      es: ->(n) { n == 1 ? :one : :other },
      fr: ->(n) { n >= 0 && n < 2 ? :one : :other },
      pt: ->(n) { n >= 0 && n < 2 ? :one : :other },
      ja: ->(_) { :other },
      ru: ->(n) { n % 10 == 1 && n % 100 != 11 ? :one : (2..4).cover?(n % 10) && !(12..14).cover?(n % 100) ? :few : :many },
      uk: ->(n) { n % 10 == 1 && n % 100 != 11 ? :one : (2..4).cover?(n % 10) && !(12..14).cover?(n % 100) ? :few : :many },
      pl: ->(n) { n == 1 ? :one : (2..4).cover?(n % 10) && !(12..14).cover?(n % 100) ? :few : :many }
    ).freeze

    def build_stack
      app = Oba.development? ? ->(env) { @broken ? raise(@broken) : @router.call(env) } : @router
      app = Debug.new(app) if Oba.development?
      middleware_list.reverse_each { |klass, args, options| app = klass.new(app, *args, **options) }
      app
    end

    def reload_if_changed
      stamp = file_stamp
      @file_stamp ||= stamp
      return if stamp == @file_stamp
      @lock.with_write_lock do
        next if stamp == @file_stamp
        @file_stamp = stamp
        @broken = nil
        reload
      rescue StandardError, ScriptError => e
        @broken = e # shown on every page until the next change
      end
    end

    def file_stamp
      Dir[path("{web,api,models,jobs,ai}/**/*.rb"), path("{web,mail}/**/*.svelte"), path("locales/*.json"), path("tmp/migrated")]
        .map { |file| [file, File.mtime(file).to_f] }.hash
    rescue Errno::ENOENT # a file disappeared while we looked
      0
    end
  end
end
