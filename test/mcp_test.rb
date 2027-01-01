require_relative "helper"

class MCPTest < Oba::Test
  NEW = "2026-07-28".freeze

  # Sends what a program sends. Programs since 2026 repeat parts of the message in headers.
  def rpc(path, method, params = {}, version: NEW, headers: {}, id: 1)
    headers = { "CONTENT_TYPE" => "application/json", "HTTP_ACCEPT" => "application/json, text/event-stream", "REMOTE_ADDR" => "127.0.0.1" }.merge(@headers, headers)
    headers["HTTP_MCP_PROTOCOL_VERSION"] = version if version
    if version == NEW
      headers.merge!("HTTP_MCP_METHOD" => method, "HTTP_MCP_NAME" => params[:name]) { |_, old, new| new || old }
      headers.delete("HTTP_MCP_NAME") unless params[:name]
      params = params.merge(_meta: { "io.modelcontextprotocol/protocolVersion": NEW, "io.modelcontextprotocol/clientCapabilities": {} })
    end
    @browser.post(path, JSON.generate({ jsonrpc: "2.0", id:, method:, params: }.compact), headers)
    @response = @browser.last_response
    json unless @response.body.empty?
  end

  def call(name, version: NEW, **arguments) = rpc("/api/open/mcp", "tools/call", { name:, arguments: }, version:)

  def test_a_new_program_finds_out_what_there_is
    use_api_token create_user
    result = rpc("/api/mcp", "server/discover")[:result]
    assert_includes result[:supportedVersions], NEW
    assert_equal "Notes for tests", result[:instructions]
    assert_equal({ tools: {} }, result[:capabilities])
    assert_equal "Test App", result.dig(:_meta, :"io.modelcontextprotocol/serverInfo", :name)
    assert_equal %w[find_notes save_note], rpc("/api/mcp", "tools/list")[:result][:tools].map { it[:name] }
    assert_equal "no-store", response["cache-control"]
  end

  def test_an_old_program_says_hello_first
    hello = rpc("/api/open/mcp", "initialize", { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "old", version: "1" } }, version: nil)
    assert_equal "2025-06-18", hello[:result][:protocolVersion]
    assert_nil response["mcp-session-id"], "any process can answer the next request"
    rpc("/api/open/mcp", "notifications/initialized", version: "2025-06-18", id: nil)
    assert_status 202
    assert_equal ["add"], rpc("/api/open/mcp", "tools/list", version: "2025-06-18")[:result][:tools].map { it[:name] }
    assert_equal "3", call("add", version: "2025-06-18", a: 2).dig(:result, :content, 0, :text)
  end

  def test_only_required_fields_are_required
    tool = rpc("/api/open/mcp", "tools/list")[:result][:tools].first
    assert_equal "Adds numbers", tool[:description]
    assert_equal ["a"], tool[:inputSchema][:required]
    assert_equal ["text"], tool[:inputSchema][:properties][:note][:required]
    assert_equal "The first number", tool[:inputSchema][:properties][:a][:description]
    assert_equal %w[a b note], Add.input.to_json_schema[:required], "AI providers want all of them"
  end

  def test_tools_run_with_checked_input
    assert_equal "3", call("add", a: 2)[:result][:content][0][:text]
    assert_equal "5x", call("add", a: 2, b: 3, note: { text: "x" }, unknown: 1)[:result][:content][0][:text]
    [{ a: "many" }, { a: 1, note: {} }, {}].each do |input|
      result = call("add", **input)[:result]
      assert_equal true, result[:isError], input.inspect
    end
  end

  def test_a_broken_tool_tells_no_details
    result = call("add", a: 13)[:result]
    assert_equal true, result[:isError]
    refute_includes response.body, "secret"
  end

  def test_the_token_decides_whose_data
    call_tool("/api/mcp", "find_notes", text: "milk")
    assert_status 401
    user = login create_user
    call_tool("/api/mcp", "find_notes", text: "milk")
    assert_status 401 # a cookie is not enough
    create_user.notes.create!(text: "milk of somebody else")
    use_api_token user
    assert_match(/id/, call_tool("/api/mcp", "save_note", text: "buy milk"))
    assert_equal '["buy milk"]', call_tool("/api/mcp", "find_notes", text: "milk")
    assert_match(/Not saved: .*reserved/, call_tool("/api/mcp", "save_note", text: "forbidden"))
    assert_equal true, json[:result][:isError]
  end

  def test_limits_count
    Oba::RateLimit.on_in_tests = true
    use_api_token create_user
    3.times { rpc("/api/mcp", "tools/list"); assert_status 200 }
    rpc("/api/mcp", "tools/list")
    assert_status 429
  ensure
    Oba::RateLimit.on_in_tests = false
  end

  def test_wrong_requests
    assert_equal(-32602, call("nothing")[:error][:code])
    rpc("/api/open/mcp", "prompts/list")
    assert_status 404
    rpc("/api/open/mcp", "tools/list", version: "1900-01-01")
    assert_status 400
    assert_includes json[:error][:data][:supported], NEW
    get "/api/open/mcp"
    assert_status 405
    assert_raises(Minitest::Assertion) { call_tool("/api/open/mcp", "nothing") }
  end

  # A page can point its own name at this computer, and then reach a server that asks for no token.
  def test_an_open_server_answers_only_to_its_own_name
    rpc("/api/open/mcp", "tools/list", headers: { "HTTP_HOST" => "evil.example" })
    assert_status 403
    use_api_token create_user
    rpc("/api/mcp", "tools/list", headers: { "HTTP_HOST" => "tunnel.example", "HTTP_ORIGIN" => "https://app.example" })
    assert_status 200
  end

  def test_it_must_be_a_post_in_api
    { web: "POST", api: "GET" }.each do |side, method|
      handler = Class.new(Oba::MCP) { tools { [] } }
      route = Oba::Router::Route.new(method:, pattern: "/mcp", file: "#{side}/mcp/#{method.downcase}.rb", handler:, side:)
      assert_raises(Oba::SetupError) { handler.check!(route) }
    end
  end
end
