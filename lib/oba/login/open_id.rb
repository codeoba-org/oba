module Oba
  module Login
    # Any service that speaks OpenID Connect, such as Okta, Auth0, Keycloak or GitLab.
    # Its addresses are read from the service itself the first time somebody logs in.
    class OpenID < Provider
      attr_reader :title

      def initialize(title, issuer:)
        super()
        @title = title
        @issuer = issuer
      end

      # The ID token comes straight from the service over HTTPS, so its signature doesn't need a second check.
      # Who it is for, how old it is and which login it belongs to do.
      def read_claims(id_token, nonce)
        claims = ::JSON.parse(Base64.urlsafe_decode64(id_token.to_s.split(".")[1].to_s))
        valid = issuers.include?(claims["iss"]) && Array(claims["aud"]) == [client_id] && claims["exp"].to_i > Time.now.to_i &&
          Rack::Utils.secure_compare(nonce, claims["nonce"].to_s)
        raise Failed, "#{title}'s answer was not valid." unless valid
        claims
      rescue ArgumentError, ::JSON::ParserError
        raise Failed, "#{title}'s answer was not valid."
      end

      private

      def scope = "openid email"
      def extra(saved) = { nonce: saved["nonce"] }
      def issuers = [@issuer]
      def authorize_url = addresses["authorization_endpoint"]
      def token_url = addresses["token_endpoint"]

      def addresses
        @addresses ||= get("#{@issuer.chomp("/")}/.well-known/openid-configuration").tap do |found|
          next if found["issuer"] == @issuer
          raise SetupError.new("The issuer of #{title} login is wrong", hint: "Write it in app.rb exactly like this: #{found["issuer"].inspect}")
        end
      end

      def person(answer, saved)
        claims = read_claims(answer["id_token"], saved["nonce"])
        Person.new(uid: claims["sub"], email: claims["email"], verified: claims["email_verified"])
      end
    end
  end
end
