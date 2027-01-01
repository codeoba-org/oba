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
