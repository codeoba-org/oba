require "rack/mock_request"

module Oba
  # The API tab of the debug page: lists the API's routes and calls them, as any user.
  # A call goes through the whole app, with its middleware, access rules and limits.
  class DebugAPI
    Result = Struct.new(:status, :type, :body, :ms, :request_id, :curl)
    LONGEST = 100_000 # letters of an answer that are shown
    TOKEN_NAME = "debug page"

    # Live connections stay open, so a form can't show them. MCP servers speak their own protocol.
    def routes
      Oba.app!.router.routes.select { it.side == :api && !(it.handler <= LiveStream) && !special?(it) }.sort_by { [it.pattern, it.method] }
    end

    def find(method, pattern) = routes.find { it.method == method && it.pattern == pattern }

    # What the form shows at first: an example that fits the route.
    def example(route)
      public_route = route.access.keys == [:public]
      { "as" => public_route || !Oba.app!.user_model? ? "" : ::User.order(id: :desc).pick(:email).to_s,
        "query" => "", "body" => body?(route) ? ::JSON.pretty_generate(example_of(route.handler.input)) : "" }
    end

    def body?(route) = route.method != "GET" && route.handler.respond_to?(:input) && !route.handler.input.empty?
    def names_in(route) = route.pattern.scan(/:(\w+)/).flatten
    def emails = Oba.app!.user_model? ? ::User.order(id: :desc).limit(50).pluck(:email) : []

    # Returns a Result, or a text that says what is wrong with the form.
    def call(route, form, from:)
      as = form["as"].to_s.strip
      user = as.empty? ? nil : ::User.find_by(email: Auth.normalize(as))
      return "There is no user with the email #{as}" if !as.empty? && user.nil?
      empty = names_in(route).find { form["param_#{it}"].to_s.strip.empty? }
      return "Fill in #{empty}" if empty
      path = route.pattern.gsub(/:(\w+)/) { Rack::Utils.escape_path(form["param_#{$1}"].strip) }
      path += "?#{form["query"].strip.delete_prefix("?")}" unless form["query"].to_s.strip.empty?
      body = form["body"].to_s.strip if route.method != "GET"
      send_request(route.method, path, body.to_s, user, from)
    rescue URI::InvalidURIError
      "The address has letters that aren't allowed. Write a space as %20."
    end

    private

    # By name, because asking for the class would load a gem that the app may not have.
    def special?(route) = route.handler.ancestors.any? { %w[Oba::WebSocket Oba::MCP].include?(it.name) }

    def send_request(method, path, body, user, from)
      env = Rack::MockRequest.env_for(Oba.url(path), method:, input: body.dup)
      env["REMOTE_ADDR"] = from
      env["CONTENT_TYPE"] = "application/json" unless body.empty?
      env["HTTP_AUTHORIZATION"] = "Bearer #{Auth.create_api_token(user, name: TOKEN_NAME, expires_at: Time.now + 600)}" if user
      start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      status, headers, answer = Oba.app!.answer(env)
      text = read(answer)
      ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - start) * 1000).round(1)
      Result.new(status, headers["content-type"].to_s, readable(text), ms, headers["x-request-id"], curl(method, path, body, user))
    ensure
      Database::APIToken.where(user_id: user.id, name: TOKEN_NAME).delete_all if user
    end

    # A stream writes into an object, and everything else is a list of texts.
    def read(answer)
      out = StringIO.new
      answer.respond_to?(:each) ? answer.each { out.write(it) } : answer.call(out)
      out.string
    ensure
      answer.close if answer.respond_to?(:close)
    end

    def readable(text)
      text = text.dup.force_encoding(Encoding::UTF_8)
      return "(#{text.bytesize} bytes that are not text)" unless text.valid_encoding?
      text = begin
        ::JSON.pretty_generate(::JSON.parse(text))
      rescue ::JSON::ParserError
        text
      end
      text.length > LONGEST ? "#{text[0, LONGEST]}\n… and #{text.length - LONGEST} more letters" : text
    end

    def curl(method, path, body, user)
      parts = ["curl", *("-X #{method}" unless method == "GET"), quote(Oba.url(path))]
      parts << '-H "Authorization: Bearer TOKEN"' if user
      parts << "-H \"Content-Type: application/json\" -d #{quote(body)}" unless body.empty?
      parts.join(" ")
    end

    # Single quotes are easier to read than Shellwords' backslashes.
    def quote(text) = text.match?(%r{\A[\w:/.\-]+\z}) ? text : "'#{text.gsub("'", %q('\\\\''))}'"

    def example_of(fields) = fields.list.to_h { [it.name, example_value(it)] }

    def example_value(field)
      options = field.options
      return options[:default] unless options[:default].nil?
      return options[:in].first if options[:in]
      case field.type
      when :string
        text = { email: "ada@example.com", password: "a long password", url: "https://example.com" }.fetch(field.name, "Example")
        text.ljust(options[:min] || 0, ".")[0, options[:max] || 1000]
      when :integer then options[:min] || 1
      when :float then options[:min] || 1.5
      when :boolean then true
      when :date then Date.today.iso8601
      when :time then Time.now.utc.iso8601
      when :object then example_of(field.children)
      when :list then [field.children ? example_of(field.children) : example_value(Fields::Field.new(field.name, options[:of], {}))]
      end
    end
  end
end
