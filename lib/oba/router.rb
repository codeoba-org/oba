module Oba
  # Turns folders into URLs. web/notes/_id/page.rb answers GET /notes/:id.
  class Router
    VERBS = %w[get post put patch delete].freeze
    Route = Struct.new(:method, :pattern, :file, :handler, :side, :component, keyword_init: true) do
      def access = Access.rule_for(self)
    end
    Node = Struct.new(:fixed, :dynamic, :name, :routes, :folder)

    attr_reader :routes, :shared

    def initialize(app)
      @app = app
      @routes = []
      @tree = node
      scan("web", "")
      scan("api", "/api")
      @shared = RouteFile.load("web/shared.rb", Shared) if File.exist?(@app.path("web/shared.rb"))
    end

    def call(env)
      request = Request.new(env)
      mounted = find_mount(request.path_info)
      return call_mounted(*mounted, env, request) if mounted

      segments = split(request.path_info)
      return redirect_without_slash(request) if segments && request.path_info.length > 1 && request.path_info.end_with?("/")
      builtin = SEO.answer(self, request) || Storage.answer(request) || (OAuth.answer(self, request) if oauth?)
      return builtin if builtin

      found, params = segments && find(segments)
      raise HTTPError.new(404) unless found&.routes&.any?
      route = found.routes[request.head? ? "GET" : request.request_method]
      unless route
        raise HTTPError.new(405, headers: { "allow" => found.routes.keys.join(", ") })
      end
      env["oba.route"] = route
      env["oba.params"] = params
      route.handler.new(request, route, params).respond
    end

    # What a URL would open, used by the tests and the sitemap.
    def match(path) = (segments = split(path)) && find(segments)&.first

    # Whether programs can log in to one of the MCP servers.
    def oauth? = @oauth ||= @routes.any? { it.handler.oauth? }

    # Finds mistakes that can be seen without running a handler.
    def check!
      @routes.each do |route|
        route.handler.check!(route)
        rule = route.access
        needs_users = rule.keys != [:public]
        if needs_users && @app.user_model? && !@app.db?
          raise SetupError.new("DATABASE_URL is missing", "#{route.file} needs a login, and users are in the database.", hint: "Set it as an environment variable, or in .env during development.")
        elsif needs_users && !@app.user_model?
          raise SetupError.new("#{route.file} requires login, but this app has no users",
            "#{route.method} #{route.pattern}", hint: "Add `access :public` to the file, or create models/user.rb.")
        end
      end
      taken = oauth? && @routes.find { it.pattern.start_with?("/oauth/", "/api/oauth/") }
      raise SetupError.new("Two things answer the same URL", "#{taken.pattern}\n#{taken.file}", hint: "oba uses /oauth for programs that log in. Rename the folder.") if taken
      @app.mounts.each_key do |path|
        clash = @routes.find { it.pattern == path || it.pattern.start_with?("#{path}/") }
        raise SetupError.new("Two things answer the same URL", "#{path} is mounted in app.rb\n#{clash.file}", hint: "Move one of them.") if clash
      end
    end

    private

    def node(name = nil, folder = nil) = Node.new({}, nil, name, {}, folder)

    def scan(side, prefix)
      root = @app.path(side)
      return unless Dir.exist?(root)
      walk(root, side, prefix.empty? ? @tree : (@tree.fixed["api"] = node(nil, side)), prefix, [], {})
    end

    def walk(dir, side, here, url, parts, params)
      here.folder ||= relative(dir)
      add_routes(dir, side, here, url, parts)
      Dir.children(dir).sort.each do |entry|
        full = File.join(dir, entry)
        next if !File.directory?(full) || entry.start_with?(".")
        unless entry.match?(/\A_?[a-z][a-z0-9_]*\z/)
          raise SetupError.new("#{relative(full)} can't be a URL folder", "Ruby needs names made of a-z, 0-9 and _, starting with a letter.", hint: "For a dash in the URL, use an underscore: sign_in becomes /sign-in.")
        end
        if entry.start_with?("_")
          name = entry.delete_prefix("_").to_sym
          clash!(url + "/:#{name}", here.dynamic.folder, relative(full), "A folder can have only one dynamic part. Rename or remove one of them.") if here.dynamic
          raise SetupError.new("#{relative(full)} uses the name :#{name} twice in one URL", hint: "Rename one of the folders.") if params[name]
          here.dynamic = node(name, relative(full))
          walk(full, side, here.dynamic, "#{url}/:#{name}", parts + [entry], params.merge(name => true))
        else
          twin = File.join(dir, "_#{entry}")
          clash!("#{url}/#{entry}", relative(full), relative(twin), "Rename one of them.") if Dir.exist?(twin)
          segment = entry.tr("_", "-")
          clash!("#{url}/#{segment}", here.fixed[segment].folder, relative(full), "Rename one of them.") if here.fixed[segment]
          here.fixed[segment] = node(nil, relative(full))
          walk(full, side, here.fixed[segment], "#{url}/#{segment}", parts + [entry], params)
        end
      end
    end

    def add_routes(dir, side, here, url, parts)
      pattern = url.empty? ? "/" : url
      if side == "web"
        ruby = File.exist?(File.join(dir, "page.rb"))
        svelte = File.exist?(File.join(dir, "page.svelte"))
        if ruby || svelte
          add(here, "GET", pattern, relative(File.join(dir, ruby ? "page.rb" : "page.svelte")), Page, side, parts.empty? ? "/" : parts.join("/"))
        end
      end
      VERBS.each do |verb|
        file = File.join(dir, "#{verb}.rb")
        next unless File.exist?(file)
        clash!(pattern, here.routes["GET"].file, relative(file), "A page already answers GET. Remove one of them.") if here.routes[verb.upcase]
        add(here, verb.upcase, pattern, relative(file), side == "api" ? JSON : (verb == "get" ? Endpoint : Action), side, nil)
      end
    end

    # `usual` is the kind of handler for this place. A page without page.rb uses Page itself.
    def add(here, method, pattern, file, usual, side, component)
      handler = file.end_with?(".rb") ? RouteFile.load(file, usual) : usual
      route = Route.new(method:, pattern:, file:, handler:, side: side.to_sym, component:)
      here.routes[method] = route
      @routes << route
    end

    def relative(path) = path.delete_prefix("#{@app.root}/")

    def clash!(url, first, second, hint)
      raise SetupError.new("Two files answer the same URL", "#{url}\n  #{first}\n  #{second}", hint:)
    end

    # --- requests ---

    # "/notes/5" -> ["notes", "5"]. Nil if the path is malformed.
    def split(path)
      return [] if path == "/" || path.empty?
      parts = path.delete_prefix("/").delete_suffix("/").split("/", -1).map { URI::RFC2396_PARSER.unescape(it).force_encoding(Encoding::UTF_8) }
      parts if parts.all? { it.valid_encoding? && !it.empty? && !it.include?("\0") }
    rescue ArgumentError
      nil
    end

    # Fixed folders win over dynamic ones. If the fixed branch has no match, the dynamic one is tried.
    def find(segments, here = @tree, params = {})
      return [here, params] if segments.empty?
      first, *rest = segments
      if (child = here.fixed[first])
        found = find(rest, child, params)
        return found if found && found.first.routes.any?
      end
      here.dynamic && find(rest, here.dynamic, params.merge(here.dynamic.name => first))
    end

    def redirect_without_slash(request)
      path = "/" + request.path_info.gsub(%r{\A/+|/+\z}, "")
      raise HTTPError.new(404) unless request.get? || request.head?
      query = request.query_string
      [301, { "location" => query.empty? ? path : "#{path}?#{query}" }, []]
    end

    def find_mount(path) = @app.mounts.find { |at, _| path == at || path.start_with?("#{at}/") }

    def call_mounted(at, rack_app, env, request)
      request.check_size!
      rack_app.call(env.merge("SCRIPT_NAME" => env["SCRIPT_NAME"].to_s + at, "PATH_INFO" => env["PATH_INFO"].delete_prefix(at)))
    end
  end
end
