require "concurrent"

module Oba
  # Small things that pages, forms and jobs can all use.
  module Helpers
    private

    # Sends mail/welcome.svelte: send_mail "welcome", to: user.email, subject: "Welcome", name: user.name
    def send_mail(...) = Mail.deliver(...)

    # Saves everything in the block, or nothing if something fails.
    def transaction(&) = ActiveRecord::Base.transaction(&)

    # Your own SQL. Returns hashes: sql("SELECT count(*) AS total FROM notes WHERE user_id = ?", 5)
    def sql(text, *values) = Database.sql(text, *values)

    def url(path) = Oba.url(path)
    def site = Oba.site
    def t(key, **values) = I18n.t(key, **values)
  end

  # Raised by `invalid`. It is an error and not a `throw`, so that a transaction around it is undone.
  class Invalid < StandardError
    attr_reader :errors

    def initialize(errors)
      @errors = errors
      super(errors.values.first)
    end
  end

  # What pages, actions and endpoints share. A new object is made for every request.
  class Handler
    include Helpers

    class << self
      attr_reader :access_rule, :limits, :file

      # Reads only as documentation here. RouteFile has already used it to choose the class.
      def kind(_name) = nil

      # The one line that says who can open this route. Subclasses don't inherit it.
      def access(rule = nil, **options) = @access_rule = Access.parse(rule, options)

      # limit 5, per: 60, by: :ip     (seconds; by: :ip, :user or the name of an input field)
      def limit(count, per:, by: :ip) = (@limits ||= []) << { count:, per:, by: }

      # Only MCP servers can let programs log in with the browser. See oauth.rb.
      def oauth? = false

      # Dynamic parts of the URL. All are required; a value of the wrong type answers 404.
      def params(&block) = field_list(:@params, block)
      def query(&block) = field_list(:@query, block)

      # Finds mistakes when the app starts.
      def check!(route)
        missing = needed_blocks.find { !method_defined?(it) }
        raise SetupError.new("#{route.file} has no `#{missing} do ... end`", hint: "It holds the code that runs for #{route.method} #{route.pattern}.") if missing
      end

      private

      # Makes words that take a block in the app's files: `blocks :run` allows `run do ... end`.
      def blocks(*names)
        define_singleton_method(:needed_blocks) { names }
        names.each do |name|
          define_singleton_method(name) do |&block|
            block ? define_method(name, &block) : raise(ArgumentError, "`#{name}` needs a block: #{name} do ... end")
          end
        end
      end

      def needed_blocks = []

      def field_list(name, block)
        block ? instance_variable_set(name, Fields.new(&block)) : instance_variable_get(name) || Fields.new
      end
    end

    attr_reader :request

    def initialize(request, route, raw_params)
      @request = request
      @route = route
      @raw_params = raw_params
      @headers = {}
    end

    # Runs the whole handler and returns a Rack response.
    def respond
      response = catch(:oba_response) do
        Access.check!(@route.access, self)
        limit = request.env.fetch("oba.max_body", 1024 * 1024)
        limit += self.class.input.max_upload if self.class.respond_to?(:input)
        request.check_size!(limit)
        read_input
        check_limits
        begin
          answer
        rescue Invalid => e
          refuse(e.errors)
        end
      end
      status, headers, body = response
      [status, @headers.merge(headers), body]
    end

    private

    # --- helpers for the app ---

    def params = @params
    def query = @query
    def input = @input
    def current_user = request.user
    def session = request.session
    def not_found(message = nil) = raise(HTTPError.new(404, message))
    def forbidden(message = nil) = raise(HTTPError.new(403, message))
    def header(name, value) = @headers[name.to_s.downcase] = value

    # Stops the handler and sends the browser to another page on this site.
    #   redirect "/notes", notice: "Note saved"
    def redirect(to, away: false, **flash)
      local = to.start_with?("/") && !to.start_with?("//") && !to.include?("\\")
      raise ArgumentError, "redirect only goes to this site. For another site, add `away: true`: #{to}" unless local || away
      session["flash"] = (session["flash"] || {}).merge(flash.transform_keys(&:to_s)) if flash.any?
      stop Inertia.redirect(request, to, away: !local)
    end

    # Stops the handler and shows the form again with a message beside one field. Undoes the transaction it is in.
    def invalid(field, message) = raise(Invalid.new({ field => message }))

    # Splits a long list into pages. The page number comes from the address: /notes?page=2
    def paginate(records, per: 20) = Pagination.new(records, page: request.query_input["page"].to_s.to_i, per:)

    # --- login ---

    def login(user) = Auth.login(request, user)
    def logout = Auth.logout(request)

    # Where to go after login: the page the visitor wanted, or the given one.
    def return_path(default = "/") = session.delete("return_to") || default

    # The page to come back to after login. For a form, that is the page it was on.
    def remember_page
      page = request.get? ? (request.fullpath if @route.component) : request.back_path
      session["return_to"] = page if page && !page.start_with?("//")
    end

    # --- inside oba ---

    def stop(response) = throw(:oba_response, response)

    # Tells a program without a valid token what it needs.
    def challenge = "Bearer"

    # The first message for each field, with the field's name from the language file.
    def model_errors(record)
      record.errors.group_by_attribute.to_h do |field, (error, *)|
        next [:form, error.message] if field == :base
        name = I18n.t("fields.#{field}", default: record.class.human_attribute_name(field))
        [field, I18n.t("errors.format", attribute: name, message: error.message)]
      end
    end

    def read_input
      fields = self.class.params
      names = @raw_params.keys
      fields = Fields.new { names.each { |name| string(name) } } if fields.empty? # plain text unless declared
      @params, errors = fields.parse(@raw_params, all_required: true)
      raise HTTPError.new(404) if errors.any?
      @query, errors = self.class.query.parse(request.query_input)
      raise HTTPError.new(404) if errors.any?
    end

    def check_limits
      return if Oba.test? && !RateLimit.on_in_tests
      self.class.limits&.each do |limit|
        who = case limit[:by]
        when :ip then request.client_ip
        when :user then current_user&.id || request.client_ip
        else @input ? @input[limit[:by]].to_s.strip.downcase : request.client_ip
        end
        wait = RateLimit.hit("#{@route.method} #{@route.pattern} #{limit[:by]} #{who}", limit[:count], limit[:per])
        too_many(wait) if wait
      end
    end

    def too_many(wait) = raise(HTTPError.new(429, headers: { "retry-after" => wait.to_s }))
    def refuse(errors) = raise(HTTPError.new(422, errors.values.first))
  end

  # The `show` line: everything the browser gets. See show.rb.
  module Output
    include Show::Words

    def show(**shape) = @show = Show.new(file, shape)
    def shows? = !@show.nil?
    def fields = @show ? @show.fields : Fields.new
  end

  # Shows a Svelte component. `load` returns its props.
  class Page < Handler
    extend Output
    RESERVED = %i[errors shared flash locale site].freeze
    blocks :load

    class << self
      def needed_blocks = [] # a page without data needs no `load`

      def show(**shape)
        taken = shape.keys & RESERVED
        raise ArgumentError, "oba uses the name `#{taken.first}` itself. Choose another one." if taken.any?
        super
      end

      # `search false` keeps a public page out of the sitemap and search results.
      def search(value = nil) = value.nil? ? @search != false : @search = value

      def check!(route)
        svelte = route.file.sub(/page\.\w+\z/, "page.svelte")
        return if File.exist?(Oba.app!.path(svelte))
        raise SetupError.new("#{route.file} has no Svelte component", hint: "Create #{svelte}.")
      end
    end

    def load = {}

    private

    def answer
      props = self.class.fields.dump(load || {}, "#{@route.file}: show")
      unless @route.access.keys == [:public] && self.class.search && Oba.app!.search_engines?
        @headers["x-robots-tag"] = "noindex"
      end
      # Private pages must not stay in shared caches or in the browser's back button after logout.
      @headers["cache-control"] ||= @route.access.keys == [:public] ? "private, no-cache" : "no-store"
      Inertia.page(request, @route.component, props)
    end
  end

  module Input
    def input(&block)
      block ? @input = Fields.new(&block) : @input || Fields.new
    end
  end

  # Handles a form. `run` usually ends with a redirect.
  class Action < Handler
    extend Input
    blocks :run

    private

    def read_input
      super
      @input, errors = self.class.input.parse(request.input)
      refuse(errors) if errors.any?
    end

    def answer
      begin
        run
      rescue ActiveRecord::RecordInvalid => e # a rule in the model, such as `validates :name, presence: true`
        refuse(model_errors(e.record))
      end
      # A forgotten redirect sends the user back to the form instead of showing an empty page.
      redirect(back)
    end

    def back = request.back_path || nearest_page

    def nearest_page
      path = request.path_info
      while path != "/"
        path = File.dirname(path)
        return path if Oba.app!.router.match(path)&.routes&.dig("GET")&.component
      end
      "/"
    end

    def refuse(errors)
      # Several forms can be on one page, so the errors are kept under the form's address.
      bag = request.env["HTTP_X_INERTIA_ERROR_BAG"]
      bag ||= request.path_info unless request.inertia?
      session["errors"] = bag ? { bag => errors } : errors
      redirect(back)
    end

    def too_many(wait)
      refuse({ form: I18n.t("oba.errors.too_many_attempts", wait: RateLimit.words(wait)) })
    end
  end

  # Answers with JSON, for apps and other servers.
  class JSON < Handler
    extend Input
    extend Output
    blocks :run

    class << self
      # The status of a successful answer: `status 201`
      def status(code = nil) = code ? @status = code : @status || 200
    end

    private

    def read_input
      super
      return if request.get? || request.head? || self.class.input.empty?
      @input, errors = self.class.input.parse(request.input)
      refuse(errors) if errors.any?
    end

    def answer
      result = run
      return [204, {}, []] unless self.class.shows?
      send_json(self.class.fields.dump(result || {}, "#{@route.file}: show"), self.class.status)
    rescue ActiveRecord::RecordInvalid => e
      refuse(model_errors(e.record))
    end

    def refuse(errors) = stop(send_json({ error: I18n.t("oba.status.422"), fields: errors }, 422))
    def redirect(*) = raise(ArgumentError, "API routes can't redirect")

    def send_json(data, status)
      [status, { "content-type" => "application/json", "cache-control" => "no-store" }, [::JSON.generate(data)]]
    end
  end

  # Full control over the response, for webhooks, downloads and streams. `run` returns a Rack response.
  class Endpoint < Handler
    extend Input
    blocks :run

    STREAMS = Concurrent::Semaphore.new([ENV.fetch("OBA_THREADS", 5).to_i - 2, 1].max)

    private

    def read_input
      super
      return if self.class.input.empty? # webhooks read the body themselves
      @input, errors = self.class.input.parse(request.input)
      refuse(errors) if errors.any?
    end

    def answer
      result = run
      return result if result.is_a?(Array) && result.size == 3
      raise ArgumentError, "#{@route.file}: `run` must return [status, headers, body], or use text, file or redirect"
    end

    def text(body, status: 200, type: "text/plain; charset=utf-8") = [status, { "content-type" => type }, [body]]

    # Sends pieces of an answer while it is being made. Keeps one Puma thread busy, so few can run at once.
    #   event_stream { |send| send.({ text: "Hello" }); send.({ finish: "complete" }) }
    def event_stream(&block)
      raise HTTPError.new(503, headers: { "retry-after" => "5" }) unless STREAMS.try_acquire
      body = proc do |socket|
        block.call(->(message) { socket.write("data: #{::JSON.generate(message)}\n\n"); socket.flush })
      rescue IOError, SystemCallError
        nil # the visitor left
      rescue => e
        Oba.log.exception(e)
        socket.write("data: #{::JSON.generate({ error: I18n.t("oba.status.500") })}\n\n") rescue nil
      ensure
        STREAMS.release
        socket.close
      end
      [200, { "content-type" => "text/event-stream", "cache-control" => "no-store", "x-accel-buffering" => "no", "connection" => "close" }, body]
    end

    # Sends a file as a download, so the browser never runs its content on this site.
    def download(body, name:, type: "application/octet-stream")
      safe = name.gsub(/[^\w.\- ]/, "_")
      body = [body] if body.is_a?(String)
      [200, { "content-type" => type, "content-disposition" => "attachment; filename=\"#{safe}\"" }, body]
    end
  end

  # Data for every page, from web/shared.rb. Runs on each page, so keep it fast.
  class Shared
    include Helpers
    extend Output

    class << self
      attr_reader :file

      def load(&block) = define_method(:load, &block)

      def for(request)
        shared = Oba.app!.router.shared or return
        shared.fields.dump(shared.new(request).load, "web/shared.rb: show")
      end
    end

    def initialize(request) = @request = request
    def load = {}

    private

    def request = @request
    def current_user = @request.user
    def session = @request.session
  end
end
