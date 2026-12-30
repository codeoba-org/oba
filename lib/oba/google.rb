require "net/http"

module Oba
  # Google login: the OAuth authorization code flow with PKCE, state and nonce.
  #   web/login/google/get.rb           -> Google.start
  #   web/login/google/callback/get.rb  -> Google.finish
  module Google
    AUTHORIZE = "https://accounts.google.com/o/oauth2/v2/auth"
    TOKEN = "https://oauth2.googleapis.com/token"
    ISSUERS = ["https://accounts.google.com", "accounts.google.com"].freeze

    class Failed < StandardError; end

    class << self
      # Returns the address at Google where the visitor logs in.
      def start(request)
        saved = { "state" => SecureRandom.urlsafe_base64(24), "nonce" => SecureRandom.urlsafe_base64(24), "verifier" => SecureRandom.urlsafe_base64(48) }
        request.session["google"] = saved
        challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(saved["verifier"]), padding: false)
        "#{AUTHORIZE}?" + URI.encode_www_form(client_id: id, redirect_uri: callback, response_type: "code", scope: "openid email",
          state: saved["state"], nonce: saved["nonce"], code_challenge: challenge, code_challenge_method: "S256")
      end

      # Returns the user, or raises Failed with a message for the login page.
      def finish(request)
        saved = request.session.delete("google")
        given = request.query_input
        raise Failed, "The login was cancelled." if given["error"]
        raise Failed, "The login took too long. Please try again." unless saved && Rack::Utils.secure_compare(saved["state"], given["state"].to_s)
        claims = read_claims(exchange(given["code"].to_s, saved["verifier"]), saved["nonce"])
        user_for(claims)
      end

      def user_for(claims)
        sub, email = claims["sub"].to_s, Auth.normalize(claims["email"])
        raise Failed, "Google did not send your account." if sub.empty? || email.empty?
        ActiveRecord::Base.transaction do
          known = Database::Identity.find_by(provider: "google", uid: sub)
          next ::User.find(known[:user_id]) if known
          raise Failed, "Your email is not verified at Google." unless claims["email_verified"] == true
          user = Auth.user_for_proven_email(email)
          Database::Identity.create!(user_id: user.id, provider: "google", uid: sub)
          user
        end
      end

      # The ID token comes straight from Google over HTTPS, so its signature doesn't need a second check.
      # Who it is for, how old it is and which login it belongs to do.
      def read_claims(id_token, nonce)
        claims = ::JSON.parse(Base64.urlsafe_decode64(id_token.to_s.split(".")[1].to_s))
        valid = ISSUERS.include?(claims["iss"]) && claims["aud"] == id && claims["exp"].to_i > Time.now.to_i &&
          Rack::Utils.secure_compare(nonce, claims["nonce"].to_s)
        raise Failed, "Google's answer was not valid." unless valid
        claims
      rescue ArgumentError, ::JSON::ParserError
        raise Failed, "Google's answer was not valid."
      end

      private

      def exchange(code, verifier)
        response = Net::HTTP.post_form(URI(TOKEN), client_id: id, client_secret: Oba.settings.google_client_secret, code:,
          code_verifier: verifier, grant_type: "authorization_code", redirect_uri: callback)
        raise Failed, "Google did not accept the login. Please try again." unless response.is_a?(Net::HTTPSuccess)
        ::JSON.parse(response.body)["id_token"]
      rescue SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError
        raise Failed, "Google can't be reached. Please try again."
      end

      def callback = Oba.url("#{Oba.app!.login_path}/google/callback")

      def id
        Oba.settings.google_client_id || raise(SetupError.new("Google login has no client ID", hint: "Set GOOGLE_CLIENT_ID and GOOGLE_CLIENT_SECRET."))
      end
    end
  end
end
