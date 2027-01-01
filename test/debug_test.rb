require_relative "helper"

# The debug page exists only in development, so these tests put it in front of the app themselves.
class DebugTest < Oba::Test
  def setup
    @debug = Oba::Debug.new(->(_) { [404, {}, []] })
  end

  def ask(path, form = nil, headers = {})
    env = Rack::MockRequest.env_for("http://localhost:3000#{path}", method: form ? "POST" : "GET", params: form, "REMOTE_ADDR" => "127.0.0.1").merge(headers)
    env["HTTP_HOST"] ||= "localhost:3000"
    @debug.call(env).last.join
  end

  def call_url(method, url) = "/_oba/api/call?#{URI.encode_www_form(method:, url:)}"

  def test_it_lists_the_api
    page = ask("/_oba/api")
    assert_includes page, "/api/notes"
    refute_includes page, ">/notes<", "only the API"
    refute_includes page, "/api/mcp", "a form can't speak MCP"
  end

  def test_it_calls_as_a_user_and_leaves_no_token
    user = create_user(email: "ada@example.com")
    assert_includes ask(call_url("POST", "/api/notes")), "&quot;text&quot;: &quot;Example&quot;"
    page = ask(call_url("POST", "/api/notes"), { as: "ada@example.com", body: '{ "text": "<b>From debug</b>" }' })
    assert_includes page, "Answer: "
    assert_equal ["<b>From debug</b>"], user.notes.pluck(:text)
    assert_includes page, "curl -X POST"
    refute_includes page, "<b>From"
    assert_equal 0, Oba::Database::APIToken.count
  end

  def test_the_rules_of_the_app_count_here_too
    create_user(email: "ada@example.com")
    assert_includes ask(call_url("GET", "/api/notes"), { as: "" }), "401"
    assert_includes ask(call_url("POST", "/api/notes"), { as: "ada@example.com", body: "{}" }), "422"
    assert_includes ask(call_url("POST", "/api/notes"), { as: "ada@example.com", body: "{ broken" }), "400"
    assert_includes ask(call_url("GET", "/api/notes"), { as: "nobody@example.com" }), "There is no user"
    assert_raises(Oba::HTTPError) { ask(call_url("GET", "/notes")) }
  end

  def test_it_only_opens_on_this_computer
    [{ "HTTP_HOST" => "abc.ngrok.app" }, { "HTTP_HOST" => "localhost.evil.com:3000" }, { "HTTP_X_FORWARDED_FOR" => "1.2.3.4" }].each do |headers|
      error = assert_raises(Oba::HTTPError, headers.inspect) { ask("/_oba/api", nil, headers) }
      assert_equal 403, error.status
    end
    assert_includes ask("/_oba/api", nil, "HTTP_HOST" => "[::1]:3000"), "API"
  end
end
