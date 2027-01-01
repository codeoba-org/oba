module Oba
  # Login for programs: people connect an MCP server by logging in with the browser, without copying a token.
  # On for every MCP server with the line `oauth true`.
  #
  #   1. The program gets a 401 that names /.well-known/oauth-protected-resource/api/mcp, and finds the addresses below.
  #   2. It opens /oauth/authorize in the browser. The user logs in and allows it. See oauth/pages.rb.
  #   3. It gets a code, and trades it at /api/oauth/token for two tokens: one for an hour, and one to get the next.
  #
  # The rules come from OAuth 2.1 and https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization.
  # One allowed program is a row in oauth_grants. Deleting it ends all its tokens.
  module OAuth
    PREFIX = "oauth_" # API tokens start with "oba_", so the two are never mixed up
    LIFETIMES = { "code" => 5 * 60, "access" => 60 * 60, "refresh" => 30 * 24 * 60 * 60 }.freeze
    # Two windows of one program may renew at the same moment, or an answer may get lost. That is not an attack.
    SECOND_CHANCE = 60
    RESOURCE = "/.well-known/oauth-protected-resource".freeze

    # An answer in the words of the protocol: { error: "invalid_grant", error_description: "..." }
    class Problem < StandardError
      attr_reader :code

      def initialize(code, message)
        @code = code
        super(message)
      end
    end

    autoload :Client, "oba/oauth/client"
    autoload :Pages, "oba/oauth/pages"

    class << self
      # The router asks this before it looks for the app's own files.
      def answer(router, request)
        path = request.path_info
        return unless path.start_with?("/oauth/", "/api/oauth/", "/.well-known/oauth-") && router.oauth?
        check_tables!
        request.check_size!
        verb = request.head? ? "GET" : request.request_method
        return Pages.new(router, request).answer(verb) if path.start_with?("/oauth/")
        return describe(router, path.delete_prefix(RESOURCE)) if verb == "GET" && path.start_with?("#{RESOURCE}/")
        case [verb, path]
        in ["GET", "/.well-known/oauth-authorization-server"] then json(metadata)
        in ["POST", "/api/oauth/register"] then json(Client.register(request.input), 201)
        in ["POST", "/api/oauth/token"] then json(trade(texts(request.input)))
        else raise HTTPError.new(404)
        end
      rescue Problem => e
        json({ error: e.code, error_description: e.message }, 400)
      end

      # The header that sends a program without a valid token to the login.
      def challenge(request)
        problem = 'error="invalid_token", ' if request.env["HTTP_AUTHORIZATION"]
        %(Bearer #{problem}resource_metadata="#{Oba.url(RESOURCE + request.path_info.gsub('"', "%22"))}")
      end

      # The MCP server at this path, if programs can log in to it.
      def server(router, path)
        handler = router.match(path)&.routes&.dig("POST")&.handler
        handler if handler&.oauth?
      end

      # "https://example.com/api/mcp" -> "/api/mcp". Nil if it is not an address on this site.
      def path_of(resource)
        uri, site = URI.parse(resource.to_s), URI.parse(Oba.site.url)
        same = uri.is_a?(URI::HTTP) && [uri.scheme, uri.host&.downcase, uri.port] == [site.scheme, site.host.downcase, site.port]
        uri.path.chomp("/") if same && uri.query.nil? && uri.fragment.nil? && uri.userinfo.nil?
      rescue URI::InvalidURIError
        nil
      end

      # Only the values that are plain text. `code[]=x` would otherwise be a list.
      def texts(input) = input.select { |_, value| value.is_a?(String) }

      # --- tokens ---

      # The user allowed a program to use the MCP server at `path`. Returns the code for the program.
      def allow(user:, client:, path:, redirect_uri:, challenge:)
        ActiveRecord::Base.transaction do
          grant = Database::OAuthGrant.create!(user_id: user.id, client_id: client.id, name: client.name, path:)
          create_token(grant, "code", redirect_uri:, challenge:)
        end
      end

      # The owner of an access token. It only works at the server that it was made for, and nowhere else in api/.
      def user(request, token)
        return unless request.env["oba.route"]&.handler&.oauth?
        row = Database::OAuthToken.find_by(token_hash: hash(token), kind: "access", expires_at: Time.now..) or return
        grant = Database::OAuthGrant.find_by(id: row[:grant_id], path: request.path_info) or return
        grant.update!(last_used_at: Time.now) if grant[:last_used_at].nil? || grant[:last_used_at] < Time.now - 60
        ::User.find_by(id: grant[:user_id])
      end

      # The programs that a user has connected.
      def programs(user)
        Database::OAuthGrant.where(user_id: user.id, id: Database::OAuthToken.where(kind: "refresh").select(:grant_id)).order(id: :desc)
      end

      def end_all(user) = (Database::OAuthGrant.where(user_id: user.id).delete_all if tables?)

      def clean
        return unless tables?
        Database::OAuthToken.where(expires_at: ...Time.now).delete_all
        Database::OAuthGrant.where.not(id: Database::OAuthToken.select(:grant_id)).delete_all
      end

      private

      def tables? = Database::OAuthGrant.table_exists?

      def check_tables!
        return if tables?
        raise SetupError.new("The tables for OAuth are missing", hint: "Run: oba migrate\nIf the app has no migration for them, copy the one in docs/mcp.md.")
      end

      def hash(token) = Digest::SHA256.hexdigest(token.to_s)

      def create_token(grant, kind, **values)
        token = PREFIX + SecureRandom.urlsafe_base64(32)
        Database::OAuthToken.create!(token_hash: hash(token), grant_id: grant.id, kind:, expires_at: Time.now + LIFETIMES.fetch(kind), **values)
        token
      end

      # --- what programs ask ---

      def metadata
        { issuer: Oba.site.url, authorization_endpoint: Oba.url("/oauth/authorize"), token_endpoint: Oba.url("/api/oauth/token"),
          registration_endpoint: Oba.url("/api/oauth/register"), response_types_supported: ["code"],
          grant_types_supported: %w[authorization_code refresh_token], code_challenge_methods_supported: ["S256"],
          token_endpoint_auth_methods_supported: ["none"], client_id_metadata_document_supported: true,
          authorization_response_iss_parameter_supported: true }
      end

      def describe(router, path)
        raise HTTPError.new(404) unless server(router, path)
        json({ resource: Oba.url(path), resource_name: Oba.site.name, authorization_servers: [Oba.site.url], bearer_methods_supported: ["header"] })
      end

      # A code or a refresh token becomes an access token and the next refresh token.
      def trade(input)
        grant = case input["grant_type"]
        when "authorization_code"
          use("code", input["code"], input) do |row|
            # Only the program that started the login knows the verifier, so a stolen code is worthless.
            proof = Base64.urlsafe_encode64(Digest::SHA256.digest(input["code_verifier"].to_s), padding: false)
            Rack::Utils.secure_compare(row[:challenge], proof) && [nil, row[:redirect_uri]].include?(input["redirect_uri"])
          end
        when "refresh_token" then use("refresh", input["refresh_token"], input) { true }
        else raise Problem.new("unsupported_grant_type", "Use authorization_code or refresh_token.")
        end
        { access_token: create_token(grant, "access"), token_type: "Bearer", expires_in: LIFETIMES["access"], refresh_token: create_token(grant, "refresh") }
      rescue ActiveRecord::RecordNotFound, ActiveRecord::InvalidForeignKey # the user disconnected the program just now
        refuse!
      end

      # Uses a token and returns its grant. Each works once. If one comes again, somebody has a copy,
      # so the whole connection ends and the user has to allow the program again.
      def use(kind, token, input)
        row = Database::OAuthToken.find_by(token_hash: hash(token), kind:, expires_at: Time.now..)
        grant = row && Database::OAuthGrant.find_by(id: row[:grant_id], client_id: input["client_id"].to_s)
        refuse! unless grant && yield(row)
        raise Problem.new("invalid_target", "This login is for #{Oba.url(grant[:path])}.") if input["resource"] && path_of(input["resource"]) != grant[:path]
        return grant if Database::OAuthToken.where(id: row.id, used_at: nil).update_all(used_at: Time.now) == 1
        return grant if kind == "refresh" && row.reload[:used_at] > Time.now - SECOND_CHANCE
        grant.delete
        Oba.log.warn("An OAuth token was used twice, so the program is disconnected", program: grant[:name], user: grant[:user_id])
        refuse!
      end

      def refuse! = raise(Problem.new("invalid_grant", "This login is not valid any more. Connect again."))

      def json(data, status = 200) = [status, { "content-type" => "application/json", "cache-control" => "no-store" }, [::JSON.generate(data)]]
    end
  end
end
