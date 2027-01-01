module Oba
  module OAuth
    # What the user sees: the question whether a program may connect, and the list of connected programs.
    # Plain HTML like the admin panel, so it also works in apps without Svelte. The texts are in locales/, under oba.oauth.
    class Pages
      # A login keeps this address in the session cookie, which browsers limit to 4 KB.
      MAX_ADDRESS = 2600

      def initialize(router, request)
        @router = router
        @request = request
      end

      def answer(verb)
        # A Svelte page can't show these pages inside itself, so the browser is told to load them as a new page.
        return [409, { "x-inertia-location" => @request.fullpath }, []] if @request.inertia? && verb == "GET"
        case [verb, @request.path_info]
        in ["GET", "/oauth/authorize"] then with_user { ask }
        in ["POST", "/oauth/authorize"] then with_user { decide }
        in ["GET", "/oauth/programs"] then with_user { html("oauth_programs", title: t("programs"), programs: OAuth.programs(user)) }
        in ["POST", "/oauth/programs"] then with_user { disconnect }
        in ["GET" | "POST", "/oauth/login"] unless Oba.app!.login_page? then login(verb)
        else raise HTTPError.new(404)
        end
      rescue Problem => e
        # Never sends the browser on. Anyone can register an address, so a mistake would become a way to lead people there.
        html("oauth_problem", status: 400, title: t("problem"), text: e.message)
      end

      private

      def user = @request.user
      def input = @input ||= OAuth.texts(@request.input)
      def t(key, **values) = I18n.t("oba.oauth.#{key}", **values)
      def go(address) = [303, { "location" => address, "cache-control" => "no-store" }, []]

      # --- login ---

      def with_user
        raise Problem.new("invalid_request", t("too_long")) if @request.fullpath.bytesize > MAX_ADDRESS
        return yield if user
        @request.session["return_to"] = @request.fullpath
        go(Oba.app!.login_page? ? Oba.app!.login_path : "/oauth/login")
      end

      # Only for apps that have no login page of their own, such as an API.
      def login(verb)
        return login_form if verb == "GET"
        email = Auth.normalize(input["email"])
        wait = too_many(email)
        return login_form(email:, error: I18n.t("oba.errors.too_many_attempts", wait: RateLimit.words(wait)), status: 429) if wait
        person = Auth.check(email, input["password"]) or return login_form(email:, error: t("wrong_password"), status: 422)
        back = @request.session.delete("return_to").to_s
        Auth.login(@request, person)
        go(back.start_with?("/oauth/") ? back : "/oauth/programs")
      end

      def too_many(email)
        return if Oba.test? && !RateLimit.on_in_tests
        [RateLimit.hit("oauth login ip #{@request.client_ip}", 20, 300), RateLimit.hit("oauth login email #{email}", 5, 300)].compact.max
      end

      def login_form(email: "", error: nil, status: 200) = html("oauth_login", status:, title: t("login"), email:, error:)

      # --- the question ---

      Wish = Struct.new(:client, :redirect_uri, :state, :challenge, :path, :server, keyword_init: true)

      # Checks everything that the program asks for. The form sends the same address again, so this runs twice.
      def wish
        query = OAuth.texts(@request.query_input)
        client = Client.find(query["client_id"], user)
        raise Problem.new("invalid_request", t("wrong_address")) unless client.redirects_to?(query["redirect_uri"].to_s)
        # Without PKCE, a stolen code would be enough to get in.
        safe = query["response_type"] == "code" && query["code_challenge_method"] == "S256" && query["code_challenge"].to_s.match?(/\A[\w-]{43}\z/)
        raise Problem.new("invalid_request", t("too_old")) unless safe
        path = query["resource"] ? OAuth.path_of(query["resource"]) : only_server
        server = path && OAuth.server(@router, path)
        raise Problem.new("invalid_target", t("wrong_server", address: Oba.site.url)) unless server
        Wish.new(client:, redirect_uri: query["redirect_uri"], state: query["state"], challenge: query["code_challenge"], path:, server:)
      end

      # Older programs don't say which server they mean. That is fine if there is only one.
      def only_server
        list = @router.routes.select { it.handler.oauth? }.map(&:pattern)
        list.first if list.one? && !list.first.include?(":")
      end

      def ask
        wish = self.wish
        html("oauth_authorize", title: t("title", program: wish.client.name), client: wish.client, about: wish.server.about, place: place(wish.redirect_uri), email: user.email)
      end

      # Where the browser goes next, because the name of a program can be a lie.
      def place(address)
        uri = URI(address)
        return t("this_computer") if Client.local?(address)
        uri.scheme == "https" ? uri.host : t("an_app", scheme: uri.scheme)
      end

      def decide
        wish = self.wish
        case input["answer"]
        when "allow"
          code = OAuth.allow(user:, client: wish.client, path: wish.path, redirect_uri: wish.redirect_uri, challenge: wish.challenge)
          Oba.log.info("OAuth program connected", program: wish.client.name, user: user.id)
          back_to_program(wish, code:)
        when "deny" then back_to_program(wish, error: "access_denied")
        when "other_account"
          Auth.logout(@request)
          with_user { nil }
        else raise HTTPError.new(400)
        end
      end

      def back_to_program(wish, **answer)
        values = URI.encode_www_form({ **answer, state: wish.state, iss: Oba.site.url }.compact)
        go("#{wish.redirect_uri}#{wish.redirect_uri.include?("?") ? "&" : "?"}#{values}")
      end

      def disconnect
        OAuth.programs(user).where(id: input["id"].to_i).delete_all
        go("/oauth/programs")
      end

      # The policy has no `form-action`, because browsers also apply it to the address after the form: the program's.
      # Nothing else may run or load here.
      def html(name, status: 200, **locals)
        text = View.render(name, layout: "oauth_layout", t: method(:t), **locals)
        [status, { "content-type" => "text/html; charset=utf-8", "cache-control" => "no-store", "x-robots-tag" => "noindex",
          "x-frame-options" => "DENY", "referrer-policy" => "same-origin",
          "content-security-policy" => "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'" }, [text]]
      end
    end
  end
end
