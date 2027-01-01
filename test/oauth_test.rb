require_relative "helper"

class OAuthTest < Oba::Test
  OAuth = Oba::OAuth
  SERVER = "/api/login/mcp".freeze
  VERIFIER = ("v" * 50).freeze
  CALLBACK = "http://127.0.0.1:9000/callback".freeze
  Grant = Oba::Database::OAuthGrant
  Token = Oba::Database::OAuthToken

  # What a browser or a program sends, without the headers of Svelte pages.
  def send_raw(verb, path, input = {}, headers = {})
    @browser.public_send(verb, path, input, @headers.merge(headers))
    @response = @browser.last_response
  end

  def register(**values)
    send_raw(:post, "/api/oauth/register", JSON.generate({ client_name: "Robot", redirect_uris: [CALLBACK] }.merge(values)), "CONTENT_TYPE" => "application/json")
    json
  end

  def wish(client_id, **values)
    "/oauth/authorize?" + URI.encode_www_form({ client_id:, redirect_uri: CALLBACK, response_type: "code", state: "s 1", code_challenge_method: "S256",
      code_challenge: Base64.urlsafe_encode64(Digest::SHA256.digest(VERIFIER), padding: false), resource: Oba.url(SERVER) }.merge(values).compact)
  end

  def answers = URI.decode_www_form(URI(response["location"]).query).to_h

  def code_for(client_id, **values)
    send_raw(:post, wish(client_id, **values), { answer: "allow" })
    assert_status 303
    answers["code"]
  end

  def trade(**values)
    send_raw(:post, "/api/oauth/token", values)
    json
  end

  def trade_code(client_id, code, **values) = trade(grant_type: "authorization_code", code:, client_id:, redirect_uri: CALLBACK, code_verifier: VERIFIER, **values)

  # Returns the program's ID and its two tokens.
  def connect(user)
    login user
    id = register[:client_id]
    tokens = trade_code(id, code_for(id))
    logout
    [id, tokens]
  end

  def works?(tokens, path = SERVER)
    use_token(tokens[:access_token])
    call_tool(path, "find_notes", text: "")
    response.status == 200
  end

  def with(object, method, answer)
    object.define_singleton_method(method) { |*args| answer.respond_to?(:call) ? answer.call(*args) : answer }
    yield
  ensure
    object.singleton_class.remove_method(method)
  end

  # Like `with`, for a method that the object itself has.
  def replacing(object, method, answer)
    old = object.method(method)
    object.define_singleton_method(method) { |*args| answer.respond_to?(:call) ? answer.call(*args) : answer }
    yield
  ensure
    object.define_singleton_method(method, old)
  end

  def test_a_program_finds_everything_by_itself_and_connects
    call_tool(SERVER, "find_notes", text: "")
    assert_status 401
    described = response["www-authenticate"][/\ABearer resource_metadata="([^"]+)"\z/, 1]
    send_raw(:get, URI(described).path)
    assert_equal Oba.url(SERVER), json[:resource]
    assert_equal [Oba.site.url], json[:authorization_servers]
    send_raw(:get, "/.well-known/oauth-authorization-server")
    assert_equal Oba.site.url, json[:issuer]
    assert_equal ["S256"], json[:code_challenge_methods_supported]
    assert_equal true, json[:client_id_metadata_document_supported]
    register_at, ask_at, trade_at = json.values_at(:registration_endpoint, :authorization_endpoint, :token_endpoint).map { URI(it).path }
    assert_equal %w[/api/oauth/register /oauth/authorize /api/oauth/token], [register_at, ask_at, trade_at]

    id = register[:client_id]
    assert_status 201
    assert_equal "none", json[:token_endpoint_auth_method]
    send_raw(:get, wish(id))
    assert_redirect "/login"
    user = create_user(email: "ada@example.com", password: "correct horse")
    post "/login", { email: "ada@example.com", password: "correct horse" }
    assert_redirect wish(id)
    follow_redirect # by Svelte, which can't show this page
    assert_status 409
    assert_equal wish(id), response["x-inertia-location"]

    send_raw(:get, wish(id))
    assert_status 200
    ["Connect Robot?", "ada@example.com", "Notes &amp; more", "a program on this computer", "chose its name itself"].each { assert_includes response.body, it }
    refute_includes response["content-security-policy"], "form-action", "browsers would block the way back to the program"
    assert_includes response["content-security-policy"], "frame-ancestors 'none'"
    assert_equal 0, Grant.count, "nothing happens before the user allows it"
    code = code_for(id)
    assert response["location"].start_with?("#{CALLBACK}?")
    assert_equal ["s 1", Oba.site.url], answers.values_at("state", "iss")

    tokens = trade_code(id, code, resource: Oba.url(SERVER))
    assert_equal ["Bearer", 3600], tokens.values_at(:token_type, :expires_in)
    assert_equal "no-store", response["cache-control"]
    refute Token.pluck(:token_hash).intersect?([code, *tokens.values]), "only hashes are stored"
    @browser.clear_cookies
    use_token tokens[:access_token]
    call_tool(SERVER, "save_note", text: "from the robot")
    assert_equal ["from the robot"], user.notes.pluck(:text)
    assert Grant.first[:last_used_at]
  end

  def test_a_token_works_only_at_its_server_and_for_an_hour
    user = create_user
    _, tokens = connect(user)
    assert works?(tokens)
    refute works?(tokens, "/api/mcp")
    get "/api/notes"
    assert_status 401
    Token.where(kind: "access").update_all(expires_at: Time.now - 1)
    refute works?(tokens)
    assert_includes response["www-authenticate"], 'error="invalid_token"'
    refute works?({ access_token: tokens[:refresh_token] }), "a refresh token opens nothing"
    use_api_token user
    call_tool(SERVER, "find_notes", text: "")
    assert_status 200 # API tokens still work
  end

  def test_a_token_for_one_server_does_not_open_another
    _, tokens = connect(create_user)
    Grant.update_all(path: "/api/other/mcp")
    refute works?(tokens)
  end

  def test_a_stolen_code_is_worthless
    login create_user
    id, other = register[:client_id], register(client_name: "Other")[:client_id]
    code = code_for(id)
    [[id, { code_verifier: "w" * 50 }], [id, { code_verifier: nil }], [other, {}], [id, { redirect_uri: "http://127.0.0.1:9000/evil" }]].each do |client_id, values|
      assert_equal "invalid_grant", trade_code(client_id, code, **values)[:error], values.inspect
      assert_status 400
    end
    assert_equal "invalid_target", trade_code(id, code, resource: Oba.url("/api/mcp"))[:error]
    assert trade_code(id, code)[:access_token]
  end

  def test_an_old_code_is_over
    login create_user
    id = register[:client_id]
    code = code_for(id)
    Token.update_all(expires_at: Time.now - 1)
    assert_equal "invalid_grant", trade_code(id, code)[:error]
  end

  def test_a_code_that_comes_twice_ends_the_connection
    login create_user
    id = register[:client_id]
    code = code_for(id)
    tokens = trade_code(id, code)
    assert works?(tokens)
    assert_equal "invalid_grant", trade_code(id, code)[:error]
    refute works?(tokens)
    assert_equal 0, Token.count
  end

  def test_refresh_tokens_change_every_time
    id, first = connect(create_user)
    renew = ->(tokens, client_id = id) { trade(grant_type: "refresh_token", refresh_token: tokens[:refresh_token], client_id:) }
    assert_equal "invalid_grant", renew.(first, register(client_name: "Other")[:client_id])[:error]
    second = renew.(first)
    refute_equal first[:refresh_token], second[:refresh_token]
    assert works?(second)
    assert renew.(first)[:access_token], "two windows may renew at the same moment"
    Token.where.not(used_at: nil).update_all(used_at: Time.now - 61)
    assert_equal "invalid_grant", renew.(first)[:error]
    refute works?(second), "somebody has a copy, so everything ends"
  end

  # Anyone can register an address. If mistakes went there, a link to this site could lead people anywhere.
  def test_wrong_wishes_stay_on_this_site
    login create_user
    id = register[:client_id]
    changed = Base64.urlsafe_encode64(JSON.generate({ name: "Robot", redirect_uris: ["https://evil.example/"] }), padding: false)
    { "client" => wish("nobody"), "no client" => wish(nil), "changed" => wish("#{changed}.#{id.split(".").last}", redirect_uri: "https://evil.example/"),
      "address" => wish(id, redirect_uri: "https://evil.example/"), "no address" => wish(id, redirect_uri: nil), "host" => wish(id, redirect_uri: "http://localhost:9000/callback"),
      "path" => wish(id, redirect_uri: "#{CALLBACK}/x"), "no PKCE" => wish(id, code_challenge: nil), "plain PKCE" => wish(id, code_challenge_method: "plain"),
      "type" => wish(id, response_type: "token"), "server" => wish(id, resource: "https://other.example#{SERVER}"), "no oauth" => wish(id, resource: Oba.url("/api/mcp")),
      "list" => "/oauth/authorize?client_id[]=x", "long" => wish(id, state: "x" * 3000) }.each do |name, address|
      %i[get post].each do |verb|
        send_raw(verb, address, verb == :post ? { answer: "allow" } : {})
        assert_equal [400, nil], [response.status, response["location"]], name
      end
    end
    assert_equal 0, Grant.count
  end

  def test_an_older_program_does_not_name_the_server
    login create_user
    id = register[:client_id]
    code_for(id, resource: nil)
    assert_equal SERVER, Grant.pick(:path)
  end

  def test_programs_on_a_computer_may_use_any_port
    login create_user
    id = register(redirect_uris: ["http://localhost/callback", "https://app.example/done?a=1", "cursor://app/done"])[:client_id]
    code_for(id, redirect_uri: "http://localhost:51234/callback")
    code_for(id, redirect_uri: "https://app.example/done?a=1")
    assert_includes response["location"], "?a=1&code="
    send_raw(:get, wish(id, redirect_uri: "https://app.example/done?a=1"))
    assert_includes response.body, "<dd>app.example</dd>"
    send_raw(:get, wish(id, redirect_uri: "cursor://app/done"))
    assert_includes response.body, "cursor: links"
    send_raw(:get, wish(id, redirect_uri: "https://app.example:81/done?a=1"))
    assert_status 400
  end

  def test_which_addresses_can_be_registered
    ["https://a.example/x", "http://localhost/x", "http://[::1]:80/x", "vscode://a.b/c", "com.example.app:/done"].each do |address|
      register(redirect_uris: [address])
      assert_status 201
    end
    ["http://a.example/x", "http://localhost.evil.example/", "http://localhost@evil.example/", "javascript:alert(1)", "JavaScript://x/%0Aalert(1)", "data:text/html,x", "file:///etc/passwd",
      "https://a.example/#x", "https:///x", "/x", "", "ht tp://x", "https://a.example/\r\nset-cookie: a=b", 5, nil].each do |address|
      assert_equal "invalid_redirect_uri", register(redirect_uris: [address])[:error], address.inspect
      assert_status 400
    end
    [nil, [], "https://a.example", [CALLBACK] * 21].each { assert_equal "invalid_redirect_uri", register(redirect_uris: it)[:error] }
    assert_equal "invalid_client_metadata", register(redirect_uris: ["https://a.example/#{"x" * 1000}"])[:error]
  end

  def test_a_name_is_only_text
    login create_user
    send_raw(:get, wish(register(client_name: "<b>Bank</b>\u202E\n")[:client_id]))
    assert_includes response.body, "Connect &lt;b&gt;Bank&lt;/b&gt;?"
    assert_equal "A program", register(client_name: { a: 1 })[:client_name]
    assert_equal 60, register(client_name: "x" * 500)[:client_name].length
  end

  # --- programs with a file about them ---

  def test_a_program_can_have_a_file_instead_of_registering
    id = "https://app.example/oauth/client.json"
    file = { client_id: id, client_name: "Editor", redirect_uris: ["http://127.0.0.1/callback"] }
    send_raw(:get, wish(id))
    assert_redirect "/login" # nothing is read for strangers
    login create_user
    reads = 0
    replacing(OAuth::Client, :download, ->(_) { reads += 1; JSON.generate(file) }) do
      send_raw(:get, wish(id))
      assert_includes response.body, "<dd>app.example</dd>"
      refute_includes response.body, "chose its name itself"
      assert trade_code(id, code_for(id))[:access_token]
      assert_equal 1, reads, "it is remembered for a while"
      send_raw(:get, wish(id, redirect_uri: "https://evil.example/"))
      assert_status 400
      # Somebody else's file, no file, and a file with a wrong address
      [file, [], file.merge(client_id: "https://evil.example/c", redirect_uris: ["http://evil.example/"])].each do |content|
        file = content
        send_raw(:get, wish("https://evil.example/c"))
        assert_status 400
      end
    end
  end

  def test_a_program_id_never_reaches_the_inside_of_the_network
    login create_user
    http = Net::HTTP.method(:new)
    replacing(Net::HTTP, :new, ->(*args) { http.call(*args).tap { |it| it.define_singleton_method(:start) { flunk "connected" } } }) do
      %w[https://localhost/c https://127.0.0.1/c https://2130706433/c https://[::1]/c https://[::ffff:10.0.0.1]/c https://169.254.169.254/latest https://10.1.2.3/c
        https://192.168.1.1/c https://0.0.0.0/c https://[fd00::1]/c https://a@1.1.1.1/c https://1.1.1.1/ https://1.1.1.1/c#x].each do |id|
        send_raw(:get, wish(id))
        assert_equal [400, nil], [response.status, response["location"]], id
      end
    end
  end

  # --- what the user can do ---

  def test_no_and_another_account
    login create_user
    id = register[:client_id]
    send_raw(:post, wish(id), { answer: "deny" })
    assert_equal({ "error" => "access_denied", "state" => "s 1", "iss" => Oba.site.url }, answers)
    send_raw(:post, wish(id))
    assert_status 400
    logout
    create_user(email: "ada@example.com", password: "correct horse")
    post "/login", { email: "ada@example.com", password: "correct horse" }
    send_raw(:post, wish(id), { answer: "other_account" })
    assert_redirect "/login"
    send_raw(:get, wish(id))
    assert_redirect "/login"
    assert_equal 0, Grant.count
  end

  def test_another_website_can_not_press_the_button
    login create_user
    send_raw(:post, wish(register[:client_id]), { answer: "allow" }, "HTTP_SEC_FETCH_SITE" => "cross-site")
    assert_status 403
    assert_equal 0, Grant.count
  end

  def test_users_see_and_end_their_programs
    user, other = create_user, create_user
    _, tokens = connect(user)
    _, others = connect(other)
    login user
    code_for(register(client_name: "Never finished")[:client_id])
    send_raw(:get, "/oauth/programs")
    assert_equal 1, response.body.scan('class="program"').size
    refute_includes response.body, "Never finished"
    send_raw(:post, "/oauth/programs", { id: Grant.find_by(user_id: other.id).id })
    assert works?(others)
    send_raw(:post, "/oauth/programs", { id: OAuth.programs(user).first.id })
    assert_redirect "/oauth/programs"
    refute works?(tokens)
  end

  def test_programs_end_with_the_account_and_its_tokens
    user = create_user
    _, tokens = connect(user)
    Oba::Auth.end_api_tokens(user)
    refute works?(tokens)
    fake = create_user(email: "owner@example.com", verified_at: nil)
    _, tokens = connect(fake)
    Oba::Auth.user_for_proven_email("owner@example.com")
    refute works?(tokens), "somebody else made the account, and connected a program"
    _, tokens = connect(gone = create_user)
    gone.destroy!
    refute works?(tokens)
  end

  def test_old_rows_are_cleaned
    user = create_user
    _, tokens = connect(user)
    Oba::Auth.clean
    assert works?(tokens)
    Token.update_all(expires_at: Time.now - 1)
    Oba::Auth.clean
    assert_equal [0, 0], [Token.count, Grant.count]
  end

  # --- apps without pages ---

  def test_an_api_has_its_own_login
    id = register[:client_id]
    send_raw(:get, "/oauth/login")
    assert_status 404
    create_user(email: "ada@example.com", password: "correct horse")
    with(Oba.app!, :login_page?, false) do
      send_raw(:get, wish(id))
      assert_redirect "/oauth/login"
      send_raw(:get, "/oauth/login")
      assert_status 200
      send_raw(:post, "/oauth/login", { email: "ada@example.com", password: "wrong" })
      assert_status 422
      assert_includes response.body, "ada@example.com"
      send_raw(:post, "/oauth/login", { email: "Ada@example.com", password: "correct horse" })
      assert_redirect wish(id)
      send_raw(:get, wish(id))
      assert_status 200
    end
  end

  def test_that_login_has_limits
    Oba::RateLimit.on_in_tests = true
    with(Oba.app!, :login_page?, false) do
      6.times { send_raw(:post, "/oauth/login", { email: "ada@example.com", password: "wrong" }) }
      assert_status 429
    end
  ensure
    Oba::RateLimit.on_in_tests = false
  end

  # --- setup ---

  def test_texts_follow_the_language
    login create_user
    send_raw(:get, wish(register[:client_id]), {}, "HTTP_ACCEPT_LANGUAGE" => "tr")
    assert_includes response.body, "İzin ver"
    assert_includes response.body, '<html lang="tr">'
    texts = %w[en tr].map { JSON.parse(File.read(File.expand_path("../lib/oba/locales/#{it}.json", __dir__)))[it]["oba"]["oauth"].keys }
    assert_equal(*texts)
  end

  def test_other_addresses_do_not_exist
    ["/oauth/nothing", "/api/oauth/token", "/.well-known/oauth-protected-resource/api/mcp", "/.well-known/oauth-protected-resource", "/.well-known/oauth-protected-resource/nothing"].each do |path|
      send_raw(:get, path)
      assert_status 404
    end
    assert_equal "unsupported_grant_type", trade(grant_type: "password")[:error]
    assert_equal "invalid_grant", trade(grant_type: "authorization_code")[:error]
  end

  def test_a_server_needs_users_for_this
    handler = Class.new(Oba::MCP) { access :public; oauth true; tools { [] } }
    route = Oba::Router::Route.new(method: "POST", pattern: "/api/x", file: "api/x/post.rb", handler:, side: :api)
    assert_match "needs no login", assert_raises(Oba::SetupError) { handler.check!(route) }.message
    router = Oba::Router.new(Oba.app!)
    router.routes << Oba::Router::Route.new(method: "GET", pattern: "/oauth/authorize", file: "web/oauth/authorize/get.rb", handler: Class.new(Oba::Endpoint) { access :public; run { nil } }, side: :web)
    assert_match "web/oauth/authorize/get.rb", assert_raises(Oba::SetupError) { router.check! }.message
  end

  def test_missing_tables_say_what_to_do
    replacing(Grant, :table_exists?, false) do
      assert_match "oba migrate", assert_raises(Oba::SetupError) { send_raw(:get, "/.well-known/oauth-authorization-server") }.message
      Oba::Auth.end_api_tokens(create_user) # apps without OAuth don't have them
      Oba::Auth.clean
    end
  end
end
