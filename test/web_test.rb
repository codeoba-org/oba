require_relative "helper"
require "tempfile"

class WebTest < Oba::Test
  def raw(method, path, headers = {}) = Rack::MockRequest.new(Oba.app!).request(method, "http://localhost:3000#{path}", headers)

  def test_first_visit_is_html_with_escaped_props
    html = visit("/")
    assert_includes html, "<!doctype html>"
    refute_includes html, "</script><script>alert(1)"
    assert_includes html, '\u003C/script>'
    assert_equal "X-Inertia", response["vary"]
    assert_includes response["content-security-policy"], "script-src 'self'"
    assert_equal "nosniff", response["x-content-type-options"]
  end

  def test_navigation_is_json
    get "/"
    assert_equal "true", response["x-inertia"]
    assert_equal "/", json[:component]
    assert_equal({}, props[:errors])
    assert_nil props[:shared][:email]
  end

  def test_an_old_frontend_reloads
    answer = raw("GET", "/", "HTTP_X_INERTIA" => "true", "HTTP_X_INERTIA_VERSION" => "old")
    assert_equal 409, answer.status
    assert_equal "http://localhost:3000/", answer["x-inertia-location"]
  end

  def test_pages_need_login_and_remember_where_you_were_going
    get "/notes?page=2"
    assert_redirect "/login"
    create_user(email: "a@example.com", password: "correct horse")
    post "/login", { email: "A@example.com ", password: "correct horse" }
    assert_redirect "/notes?page=2"
    follow_redirect
    assert_status 200
    assert_equal "a@example.com", props[:shared][:email]
    assert_equal "no-store", response["cache-control"]
  end

  def test_wrong_password_and_unknown_email_look_the_same
    create_user(email: "a@example.com", password: "correct horse")
    post "/login", { email: "a@example.com", password: "nope" }
    first = follow_redirect && props[:errors]
    post "/login", { email: "zzz@example.com", password: "nope" }
    assert_equal first, follow_redirect && props[:errors]
  end

  def test_a_user_cannot_open_another_users_note
    note = create_user.notes.create!(text: "private")
    login create_user
    get "/notes/#{note.id}"
    assert_status 404
    delete "/notes/#{note.id}"
    assert_status 404
    assert Note.find_by(id: note.id)
  end

  def test_action_saves_and_flashes
    user = login create_user
    post "/notes", { text: "hi" }
    assert_redirect "/notes"
    follow_redirect
    assert_equal({ notice: "Saved" }, flash)
    assert_equal ["hi"], props[:notes].map { it[:text] }
    assert_equal [[CountJob, 5]], jobs
    get "/notes"
    assert_equal({}, flash)
    assert_equal 1, user.notes.size
  end

  def test_invalid_input_never_reaches_call
    login create_user
    get "/notes/new"
    post "/notes", { text: "" }
    assert_redirect "/notes/new"
    assert_invalid :text, /required/
    post "/notes", { text: "taken" }
    assert_invalid :text, "Taken"
    assert_equal 0, Note.count
  end

  def test_several_forms_keep_their_errors_apart
    user = login create_user
    get "/settings"
    @headers["HTTP_X_INERTIA_ERROR_BAG"] = "/settings/email"
    post "/settings/email", { email: "nope" }
    assert_redirect "/settings"
    @headers.delete("HTTP_X_INERTIA_ERROR_BAG")
    follow_redirect
    assert_equal ["/settings/email"], props[:errors].keys.map(&:to_s)
    assert user
  end

  def test_back_ignores_other_sites_and_falls_back_to_the_parent_page
    login create_user
    @last_page = "https://evil.example/settings"
    post "/settings/password", { password: "x" }
    assert_redirect "/settings"
  end

  def test_an_action_without_a_redirect_goes_back
    login create_user
    get "/settings"
    post "/settings/password", { password: "long enough" }
    assert_redirect "/settings"
  end

  def test_params_with_a_wrong_type_are_404
    login create_user
    get "/notes/abc"
    assert_status 404
    get "/notes/new"
    assert_equal "notes/new", json[:component]
  end

  def test_unknown_urls_methods_and_slashes
    assert_equal 404, raw("GET", "/nothing").status
    assert_equal 405, raw("DELETE", "/").status
    assert_equal "/notes", raw("GET", "/notes/")["location"]
    assert_equal 404, raw("GET", "//evil.example/").status
    assert_equal 404, raw("GET", "/%ff").status
    assert_equal 404, raw("GET", "/a%00b").status
  end

  def test_forms_from_other_sites_are_refused
    assert_equal 403, raw("POST", "/login", "HTTP_SEC_FETCH_SITE" => "cross-site").status
    assert_equal 403, raw("POST", "/login", "HTTP_SEC_FETCH_SITE" => "same-site").status
    assert_equal 403, raw("POST", "/login", "HTTP_ORIGIN" => "https://evil.example").status
    assert_equal 403, raw("POST", "/login", "HTTP_ORIGIN" => "null").status
    assert_equal 303, raw("POST", "/login", "HTTP_SEC_FETCH_SITE" => "same-origin").status
    assert_equal 303, raw("POST", "/login", "HTTP_ORIGIN" => "http://localhost:3000").status
  end

  def test_plain_html_forms_work_without_javascript
    answer = raw("POST", "/login", input: "email=&password=x", "CONTENT_TYPE" => "application/x-www-form-urlencoded", "HTTP_REFERER" => "http://localhost:3000/login")
    assert_equal 303, answer.status
    assert_equal "/login", answer["location"]
  end

  def test_bad_json_and_large_bodies
    assert_equal 400, raw("POST", "/login", input: "{", "CONTENT_TYPE" => "application/json").status
    assert_equal 400, raw("POST", "/login", input: "[1]", "CONTENT_TYPE" => "application/json").status
    assert_equal 413, raw("POST", "/login", input: "a" * (1024 * 1024 + 1), "CONTENT_TYPE" => "application/json").status
  end

  def test_uploads_check_the_content_and_the_size
    login create_user
    png = Tempfile.new(["a", ".png"]).tap { it.binmode; it.write("\x89PNG\r\n\x1A\n".b + "0" * (1024 * 1024 + 500_000)); it.flush }
    post "/upload", { avatar: upload(png.path, "image/png") }
    follow_redirect
    assert_equal({ notice: "image/png" }, flash)
    fake = Tempfile.new(["b", ".png"]).tap { it.write("<html><script>alert(1)</script></html>"); it.flush }
    get "/upload"
    post "/upload", { avatar: upload(fake.path, "image/png") }
    assert_invalid :avatar, /not allowed/
  end

  def test_invalid_undoes_the_transaction_and_redirect_keeps_it
    login create_user
    post "/notes/both", { stop: "invalid" }
    assert_invalid :stop, "Not this one"
    assert_equal 0, Note.count
    post "/notes/both", { stop: "redirect" }
    assert_redirect "/notes"
    assert_equal 1, Note.count
  end

  def test_access_rules
    login create_user(verified_at: nil)
    get "/members/verified"
    assert_redirect "/verify"
    get "/members/admin"
    assert_status 403
    get "/login"
    assert_redirect "/"
    get "/members/recent"
    assert_status 200
    Oba::Database::Session.update_all(confirmed_at: Time.now - 3600)
    get "/members/recent"
    assert_redirect "/login/confirm"
    login create_user(role: "admin")
    get "/members/admin"
    assert_status 200
  end

  def test_partial_reloads
    login create_user
    get "/notes"
    @headers.merge!("HTTP_X_INERTIA_PARTIAL_COMPONENT" => "notes", "HTTP_X_INERTIA_PARTIAL_DATA" => "notes")
    get "/notes"
    assert_equal %i[errors notes], props.keys.sort
  end

  def test_pagination
    user = login create_user
    5.times { user.notes.create!(text: it.to_s) }
    get "/notes", { page: 2 }
    assert_equal %w[2 1], props[:notes].map { it[:text] }
    assert_equal({ current: 2, last: 3, total: 5 }, props[:pages])
    get "/notes", { page: 99 }
    assert_equal 3, props[:pages][:current]
  end

  def test_missing_props_name_the_field
    error = assert_raises(Oba::Fields::DumpError) { get "/down" }
    assert_match(%r{web/down/page.rb: show.missing is missing}, error.message)
  end

  def test_limits
    Oba::RateLimit.on_in_tests = true
    3.times { post "/login", { email: "a@example.com", password: "x" } }
    assert_match "Wrong", (follow_redirect && props[:errors][:password])
    post "/login", { email: "a@example.com", password: "x" }
    follow_redirect
    assert_match(/Too many attempts/, props[:errors][:form])
    2.times { assert_equal 200, raw("GET", "/api/open").status }
    answer = raw("GET", "/api/open")
    assert_equal 429, answer.status
    assert_operator answer["retry-after"].to_i, :>, 0
  ensure
    Oba::RateLimit.on_in_tests = false
  end

  def test_downloads_and_static_files
    answer = raw("GET", "/raw")
    assert_equal 'attachment; filename="notes.csv"', answer["content-disposition"]
    assert_equal "hello\n", raw("GET", "/hello.txt").body
    ["/../app.rb", "/%2e%2e/app.rb", "/.env", "/..%2fapp.rb"].each { |path| refute_equal 200, raw("GET", path).status, path }
  end

  def test_robots_and_sitemap
    assert_includes raw("GET", "/robots.txt").body, "Sitemap: http://localhost:3000/sitemap.xml"
    xml = raw("GET", "/sitemap.xml").body
    assert_includes xml, "<loc>http://localhost:3000/</loc>"
    refute_includes xml, "notes"
    get "/"
    assert_equal "noindex", response["x-robots-tag"] # not production
  end
end

class APITest < Oba::Test
  def test_needs_a_token_and_ignores_cookies
    user = login create_user
    get "/api/notes"
    assert_status 401
    use_api_token user
    user.notes.create!(text: "a")
    get "/api/notes"
    assert_equal ["a"], json[:notes].map { it[:text] }
    post "/api/notes", { text: "b" }
    assert_status 201
    post "/api/notes", {}
    assert_status 422
    assert_invalid :text, /required/
    get "/api/nothing"
    assert_status 404
    assert_equal "This page does not exist.", json[:error]
  end

  def test_rules_that_send_people_elsewhere_answer_403
    get "/api/members/guest"
    assert_status 200
    use_api_token create_user(verified_at: nil)
    %w[verified guest].each do |rule|
      get "/api/members/#{rule}"
      assert_status 403
    end
    use_api_token create_user
    get "/api/members/verified"
    assert_status 200
  end

  def test_invalid_undoes_the_transaction
    use_api_token create_user
    post "/api/notes/both"
    assert_invalid :text, "Not this one"
    assert_equal 0, Note.count
  end

  def test_expired_tokens
    token = Oba::Auth.create_api_token(create_user, name: "old", expires_at: Time.now - 1)
    @headers["HTTP_AUTHORIZATION"] = "Bearer #{token}"
    get "/api/notes"
    assert_status 401
  end
end
