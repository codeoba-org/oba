module Oba
  module Login
    # OpenID Connect with fixed addresses, so the first login needs no extra request.
    class Google < OpenID
      def initialize = super("Google", issuer: "https://accounts.google.com")

      private

      def issuers = ["https://accounts.google.com", "accounts.google.com"]
      def authorize_url = "https://accounts.google.com/o/oauth2/v2/auth"
      def token_url = "https://oauth2.googleapis.com/token"
    end
  end
end
