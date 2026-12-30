require_relative "helper"

class AuthTest < Oba::Test
  Auth = Oba::Auth

  def request(session = {}, query = "") = Oba::Request.new(Rack::MockRequest.env_for("/x?#{query}", "rack.session" => session))

  def test_login_makes_a_new_session_and_logout_ends_it
    user, session = create_user, {}
    Auth.login(request(session), user)
    first = session["login"]
    Auth.login(request(session), user)
    refute_equal first, session["login"]
    assert_equal 1, Oba::Database::Session.where(user_id: user.id).count, "the old login must be gone"
    assert_equal user, request(session).user
    refute_includes Oba::Database::Session.pluck(:token_hash), session["login"], "only a hash is stored"
    Auth.logout(request(session))
    assert_nil request(session).user
  end

  def test_old_sessions_end_and_active_ones_are_extended
    user, session = create_user, {}
    Auth.login(request(session), user)
    Oba::Database::Session.update_all(expires_at: Time.now + 60)
    assert request(session).user
    assert_operator Oba::Database::Session.pick(:expires_at), :>, Time.now + Auth::LIFETIME - 60
    Oba::Database::Session.update_all(expires_at: Time.now - 1)
    assert_nil request(session).user
  end

  def test_passwords
    user = create_user(email: "ada@example.com", password: "correct horse")
    assert_equal user, Auth.check(" ADA@example.com ", "correct horse")
    assert_nil Auth.check("ada@example.com", "wrong")
    assert_nil Auth.check("nobody@example.com", "correct horse")
    refute Auth.password?(create_user, ""), "an account without a password can't use one"
    assert_raises(ArgumentError) { Auth.hash_password("x" * 73) }
    refute Auth.password?(create_user(password: "x" * 72), "x" * 72 + "y"), "bcrypt would ignore the end"
  end

  def test_tokens_work_once_and_only_for_their_purpose
    token = Auth.create_token(:login, email: "a@example.com")
    assert_nil Auth.use_token(:reset, token)
    assert_equal "a@example.com", Auth.use_token(:login, token)[:email]
    assert_nil Auth.use_token(:login, token)
    old = Auth.create_token(:login, email: "a@example.com")
    Oba::Database::AuthToken.update_all(expires_at: Time.now - 1)
    assert_nil Auth.use_token(:login, old)
  end

  def test_an_account_made_by_someone_else_is_cleaned_before_the_owner_gets_it
    fake = create_user(email: "owner@example.com", password: "attacker knows", verified_at: nil)
    session = {}
    Auth.login(request(session), fake)
    api = Auth.create_api_token(fake, name: "x")
    owner = Auth.user_for_proven_email("Owner@example.com")
    assert_equal fake.id, owner.id
    assert_nil Auth.check("owner@example.com", "attacker knows")
    assert_nil request(session).user
    env = Rack::MockRequest.env_for("/api/x", "HTTP_AUTHORIZATION" => "Bearer #{api}")
    assert_nil Auth.api_user(Oba::Request.new(env))
  end

  def test_a_new_password_ends_all_sessions
    user, session = create_user(password: "old password"), {}
    Auth.login(request(session), user)
    token = Auth.create_token(:reset, email: user.email, user:)
    assert Auth.reset_password(token, "new password")
    assert_nil request(session).user
    assert Auth.check(user.email, "new password")
    refute Auth.reset_password(token, "again again")
  end

  def test_only_the_logged_in_owner_verifies_an_email
    user, other = create_user(verified_at: nil), create_user(verified_at: nil)
    token = Auth.create_token(:verify, email: user.email, user:)
    refute Auth.verify_email(other, token)
    assert Auth.verify_email(user, token)
    assert user.reload.verified_at
    refute other.reload.verified_at
  end
end

class GoogleTest < Oba::Test
  Google = Oba::Google

  def setup
    Oba.settings.define_singleton_method(:google_client_id) { "client-1" }
    Oba.settings.define_singleton_method(:google_client_secret) { "secret" }
  end

  def claims(**changes) = { iss: "https://accounts.google.com", aud: "client-1", exp: Time.now.to_i + 60, nonce: "n", sub: "g1", email: "ada@example.com", email_verified: true, **changes }
  def token(...) = "x.#{Base64.urlsafe_encode64(JSON.generate(claims(...)), padding: false)}.y"

  def request(session, query) = Oba::Request.new(Rack::MockRequest.env_for("/login/google/callback?#{query}", "rack.session" => session))

  def test_start_uses_state_nonce_and_pkce
    session = {}
    query = URI.decode_www_form(URI(Google.start(request(session, ""))).query).to_h
    assert_equal session["google"]["state"], query["state"]
    assert_equal "S256", query["code_challenge_method"]
    refute_includes query.values, session["google"]["verifier"], "the verifier must stay secret"
  end

  def test_the_answer_must_be_meant_for_this_app_and_login
    assert Google.read_claims(token, "n")
    [{ aud: "other" }, { iss: "https://evil.example" }, { exp: 1 }, { nonce: "other" }].each do |change|
      assert_raises(Google::Failed, change.inspect) { Google.read_claims(token(**change), "n") }
    end
    assert_raises(Google::Failed) { Google.read_claims("rubbish", "n") }
  end

  def test_a_wrong_state_stops
    assert_raises(Google::Failed) { Google.finish(request({ "google" => { "state" => "a", "nonce" => "n", "verifier" => "v" } }, "state=b&code=1")) }
    assert_raises(Google::Failed) { Google.finish(request({}, "state=b&code=1")) }
  end

  def test_accounts_are_found_by_google_id_not_by_email
    user = Google.user_for(claims.transform_keys(&:to_s))
    assert_equal user, Google.user_for(claims(email: "new@example.com").transform_keys(&:to_s))
    assert_raises(Google::Failed) { Google.user_for(claims(sub: "g2", email: "b@example.com", email_verified: false).transform_keys(&:to_s)) }
  end
end
