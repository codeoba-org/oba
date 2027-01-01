require "net/http"

module Oba
  # Login with an account from another service, such as Google. Every service is a small adapter with the same methods,
  # so the app needs the same two files for all of them:
  #   web/login/_provider/get.rb           -> Login.start
  #   web/login/_provider/callback/get.rb  -> Login.finish
  #
  # `login :google, :github` in app.rb turns on the ones that come with oba. An adapter of your own gets a name:
  #   login okta: Oba::Login::OpenID.new("Okta", issuer: "https://example.okta.com")
  module Login
    autoload :OpenID, "oba/login/open_id"
    autoload :Google, "oba/login/google"
    autoload :GitHub, "oba/login/github"

    BUILT_IN = { google: -> { Google.new }, github: -> { GitHub.new } }.freeze

    # The message is shown on the login page.
    class Failed < StandardError; end

    # What an adapter returns. `uid` never changes, but the email can. `verified` says whether the service checked the email.
    Person = Struct.new(:uid, :email, :verified, keyword_init: true)

    class << self
      # Returns the address where the visitor logs in.
      def start(name, request)
        provider = provider(name)
        saved = { "state" => SecureRandom.urlsafe_base64(24), "nonce" => SecureRandom.urlsafe_base64(24), "verifier" => SecureRandom.urlsafe_base64(48) }
        request.session[place(provider)] = saved
        provider.start(saved)
      end

      # Returns the user, or raises Failed.
      def finish(name, request)
        provider = provider(name)
        saved = request.session.delete(place(provider))
        given = request.query_input
        raise Failed, "The login was cancelled." if given["error"]
        raise Failed, "The login took too long. Please try again." unless saved && Rack::Utils.secure_compare(saved["state"], given["state"].to_s)
        user_for(provider, provider.finish(given["code"].to_s, saved))
      end

      # Finds people by the service's ID for them, and by email only the first time, because emails change.
      def user_for(provider, person)
        uid, email = person.uid.to_s, Auth.normalize(person.email)
        raise Failed, "#{provider.title} did not send your account." if uid.empty?
        ActiveRecord::Base.transaction do
          known = Database::Identity.find_by(provider: provider.name, uid:)
          next ::User.find(known[:user_id]) if known
          raise Failed, "#{provider.title} did not send your email." if email.empty?
          raise Failed, "Your email is not verified at #{provider.title}." unless person.verified == true
          user = Auth.user_for_proven_email(email)
          Database::Identity.create!(user_id: user.id, provider: provider.name, uid:)
          user
        end
      end

      private

      # Only the ones in app.rb. The name comes from the address, so it can be anything.
      def provider(name) = Oba.app!.login_providers.find { |key, _| key.to_s == name.to_s }&.last || raise(HTTPError.new(404))

      # Each service has its own place in the session, so an answer from one is never accepted for another.
      def place(provider) = "login_#{provider.name}"
    end

    # The part that all services share: the OAuth authorization code flow with PKCE and state.
    # An adapter needs `title`, `authorize_url`, `token_url`, `scope` and `person(answer, saved)`.
    class Provider
      attr_reader :name

      # oba calls this with the name from app.rb. It is used in addresses, in settings and in the database.
      def named(name)
        @name = name.to_s
        self
      end

      def start(saved)
        challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(saved["verifier"]), padding: false)
        "#{authorize_url}?" + URI.encode_www_form(client_id:, redirect_uri: callback, response_type: "code", scope:,
          state: saved["state"], code_challenge: challenge, code_challenge_method: "S256", **extra(saved))
      end

      # Exchanges the code for the person who logged in.
      def finish(code, saved)
        request = Net::HTTP::Post.new(URI(token_url), "accept" => "application/json")
        request.set_form_data(client_id:, client_secret:, code:, code_verifier: saved["verifier"], grant_type: "authorization_code", redirect_uri: callback)
        person(send_request(request), saved)
      end

      def client_id = setting("client_id")
      def client_secret = setting("client_secret")

      private

      # More parameters for the service's login page.
      def extra(_saved) = {}
      def callback = Oba.url("#{Oba.app!.login_path}/#{name}/callback")

      def setting(part)
        Oba.settings.public_send("#{name}_#{part}") ||
          raise(SetupError.new("#{title} login has no keys", hint: "Set #{name.upcase}_CLIENT_ID and #{name.upcase}_CLIENT_SECRET."))
      end

      def get(url, token: nil)
        headers = { "accept" => "application/json", "user-agent" => "oba" }
        headers["authorization"] = "Bearer #{token}" if token
        send_request(Net::HTTP::Get.new(URI(url), headers))
      end

      def send_request(request)
        uri = request.uri
        response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 10, read_timeout: 10) { it.request(request) }
        raise Failed, "#{title} did not accept the login. Please try again." unless response.is_a?(Net::HTTPSuccess)
        ::JSON.parse(response.body)
      rescue SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, EOFError
        raise Failed, "#{title} can't be reached. Please try again."
      rescue ::JSON::ParserError
        raise Failed, "#{title}'s answer was not valid."
      end
    end
  end
end
