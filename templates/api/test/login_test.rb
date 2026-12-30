require_relative "test_helper"

class LoginTest < Oba::Test
  def test_signup_and_verification
    post "/api/signup", { email: "Ada@example.com", password: "a long password" }
    assert_status 201
    use_token json[:token]
    run_jobs
    assert_equal "ada@example.com", emails.last.to
    post "/api/verify", { code: emails.last.props[:code] }
    assert_status 204
    get "/api/me"
    assert json[:user][:verified]
  end

  def test_an_email_can_have_only_one_account
    create_user(email: "ada@example.com")
    post "/api/signup", { email: "ada@example.com", password: "a long password" }
    assert_status 422
    assert json[:fields][:email]
  end

  def test_login_and_logout
    create_user(email: "ada@example.com", password: "a long password")
    post "/api/login", { email: "ada@example.com", password: "wrong" }
    assert_status 422
    post "/api/login", { email: "ada@example.com", password: "a long password" }
    use_token json[:token]
    get "/api/me"
    assert_equal "ada@example.com", json[:user][:email]
    post "/api/logout"
    assert_status 204
    get "/api/me"
    assert_status 401
  end

  def test_a_new_password_logs_out_every_device
    user = create_user(email: "ada@example.com", password: "a long password")
    use_api_token user
    post "/api/password/forgot", { email: "ada@example.com" }
    run_jobs
    code = emails.last.props[:code]
    post "/api/password/reset", { code:, password: "another password" }
    assert_status 200
    get "/api/me"
    assert_status 401
    assert Oba::Auth.check("ada@example.com", "another password")
    post "/api/password/reset", { code:, password: "a third password" }
    assert_status 422
  end

  def test_forgot_password_does_not_reveal_accounts
    post "/api/password/forgot", { email: "nobody@example.com" }
    assert_status 204
    run_jobs
    assert_empty emails
  end
end
