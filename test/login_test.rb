require_relative "helper"

# A small copy of an OpenID Connect service.
class FakeOpenID
  class << self
    attr_accessor :claims, :sent
  end

  def call(env)
    request = Rack::Request.new(env)
    here = "http://127.0.0.1:#{request.port}"
    answer = case request.path
    when "/.well-known/openid-configuration" then { issuer: here, authorization_endpoint: "#{here}/authorize", token_endpoint: "#{here}/token" }
    when "/token"
      self.class.sent = request.params
      { id_token: "x.#{Base64.urlsafe_encode64(JSON.generate({ iss: here, **self.class.claims }), padding: false)}.y" }
    end
    [200, { "content-type" => "application/json" }, [JSON.generate(answer)]]
  end
end

class LoginTest < Oba::Test
  Login = Oba::Login
  PORT = serve(FakeOpenID.new)

  def setup
    %w[google github okta].each do |name|
      Oba.settings.define_singleton_method("#{name}_client_id") { "client-1" }
      Oba.settings.define_singleton_method("#{name}_client_secret") { "secret" }
    end
    Oba.app!.login_providers[:okta] = Login::OpenID.new("Okta", issuer: "http://127.0.0.1:#{PORT}").named(:okta)
  end

  def teardown
    Oba.app!.login_providers.delete(:okta)
    super
  end

  def google = Oba.app!.login_providers[:google]
  def github = Oba.app!.login_providers[:github]
  def claims(**changes) = { iss: "https://accounts.google.com", aud: "client-1", exp: Time.now.to_i + 60, nonce: "n", sub: "g1", email: "ada@example.com", email_verified: true, **changes }
  def token(...) = "x.#{Base64.urlsafe_encode64(JSON.generate(claims(...)), padding: false)}.y"
  def person(uid, email, verified: true) = Login::Person.new(uid:, email:, verified:)
  def request(session, query) = Oba::Request.new(Rack::MockRequest.env_for("/login/google/callback?#{query}", "rack.session" => session))
  def sent_to = URI.decode_www_form(URI(response.headers["location"] || response.headers["x-inertia-location"]).query).to_h

  def test_start_uses_state_nonce_and_pkce
    session = {}
    query = URI.decode_www_form(URI(Login.start("google", request(session, ""))).query).to_h
    saved = session["login_google"]
    assert_equal saved.values_at("state", "nonce"), query.values_at("state", "nonce")
    assert_equal "S256", query["code_challenge_method"]
    assert_equal "#{Oba.site.url}/login/google/callback", query["redirect_uri"]
    refute_includes query.values, saved["verifier"], "the verifier must stay secret"
  end

  def test_the_answer_must_be_meant_for_this_app_and_login
    assert google.read_claims(token, "n")
    [{ aud: "other" }, { aud: %w[client-1 other] }, { iss: "https://evil.example" }, { exp: 1 }, { nonce: "other" }].each do |change|
      assert_raises(Login::Failed, change.inspect) { google.read_claims(token(**change), "n") }
    end
    assert_raises(Login::Failed) { google.read_claims("rubbish", "n") }
  end

  def test_a_wrong_state_stops
    saved = { "state" => "a", "nonce" => "n", "verifier" => "v" }
    assert_raises(Login::Failed) { Login.finish("google", request({ "login_google" => saved }, "state=b&code=1")) }
    assert_raises(Login::Failed) { Login.finish("google", request({}, "state=b&code=1")) }
    assert_raises(Login::Failed, "an answer from another service") { Login.finish("google", request({ "login_github" => saved }, "state=a&code=1")) }
  end

  def test_accounts_are_found_by_id_not_by_email
    user = Login.user_for(google, person("g1", "ada@example.com"))
    assert_equal user, Login.user_for(google, person("g1", "new@example.com"))
    assert_equal user, Login.user_for(github, person(7, "ada@example.com")), "one user can have several"
    refute_equal user, Login.user_for(github, person("g1", "b@example.com")), "the same ID at another service is somebody else"
    assert_raises(Login::Failed) { Login.user_for(google, person("g2", "c@example.com", verified: false)) }
    assert_raises(Login::Failed) { Login.user_for(google, person(nil, "c@example.com")) }
  end

  def test_only_services_in_app_rb_have_an_address
    %w[gitlab confirm].each do |name|
      get "/login/#{name}/callback"
      assert_status 404
    end
  end

  def test_an_openid_service_from_start_to_end
    get "/login/okta"
    query = sent_to
    FakeOpenID.claims = { aud: "client-1", exp: Time.now.to_i + 60, nonce: query["nonce"], sub: "o1", email: "Grace@example.com", email_verified: true }
    get "/login/okta/callback?state=#{query["state"]}&code=abc"
    assert_redirect "/notes"
    assert_equal ["abc", "secret"], FakeOpenID.sent.values_at("code", "client_secret")
    assert_equal query["code_challenge"], Base64.urlsafe_encode64(Digest::SHA256.digest(FakeOpenID.sent["code_verifier"]), padding: false)
    assert_equal ["okta", "o1"], Oba::Database::Identity.find_by(user_id: User.find_by(email: "grace@example.com").id).then { [it.provider, it.uid] }
    get "/notes"
    assert_status 200
    get "/login/okta/callback?state=#{query["state"]}&code=abc"
    assert_redirect "/login"
  end

  def test_github_takes_the_verified_primary_email
    emails = [{ "email" => "old@example.com", "primary" => false, "verified" => true }, { "email" => "ada@example.com", "primary" => true, "verified" => true }]
    provider = Login::GitHub.new.named(:github)
    provider.define_singleton_method(:send_request) do |request|
      { "/login/oauth/access_token" => { "access_token" => "t" }, "/user" => { "id" => 5 }, "/user/emails" => emails }.fetch(request.uri.path)
    end
    assert_equal person(5, "ada@example.com"), provider.finish("code", { "verifier" => "v" })
    provider.define_singleton_method(:send_request) { |_| { "error" => "bad_verification_code" } }
    assert_raises(Login::Failed) { provider.finish("code", { "verifier" => "v" }) }
  end

  def test_mistakes_in_app_rb
    app = Oba::App.allocate
    assert_includes assert_raises(Oba::SetupError) { app.login(:gitlab) }.message, ":github"
    assert_raises(Oba::SetupError) { app.login("My-SSO": google) }
    assert_includes assert_raises(Oba::SetupError) { app.payments(:paypal) }.message, ":polar"
  end
end
