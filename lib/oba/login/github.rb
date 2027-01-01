module Oba
  module Login
    # GitHub has no ID token, so the person is read from its API.
    class GitHub < Provider
      def title = "GitHub"

      private

      def scope = "user:email"
      def authorize_url = "https://github.com/login/oauth/authorize"
      def token_url = "https://github.com/login/oauth/access_token"

      def person(answer, _saved)
        # GitHub answers 200 even when the code is wrong.
        token = answer["access_token"] or raise Failed, "GitHub did not accept the login. Please try again."
        # The email on the profile may be missing or unverified. This list says which one is.
        email = get("https://api.github.com/user/emails", token:).find { it["primary"] } || {}
        Person.new(uid: get("https://api.github.com/user", token:)["id"], email: email["email"], verified: email["verified"])
      end
    end
  end
end
