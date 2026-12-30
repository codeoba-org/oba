require_relative "helper"

# The real gems talk to this small copy of both APIs. `script` holds the next answers.
class FakeProviders
  class << self
    attr_accessor :script, :requests, :broken_pipe
  end

  def call(env)
    request = Rack::Request.new(env)
    self.class.requests << [request.path, JSON.parse(request.body.read), env]
    events = self.class.script.shift
    return [500, { "content-type" => "application/json" }, ["{}"]] unless events
    [200, { "content-type" => "text/event-stream" }, events.map { "event: #{it[:type]}\ndata: #{JSON.generate(it)}\n\n" }]
  end
end

module Script
  module_function

  # blocks: "text" or { name:, input: }
  def claude(*blocks, stop: "end_turn")
    [{ type: "message_start", message: { id: "msg_1", type: "message", role: "assistant", model: "m", content: [], stop_reason: nil, stop_sequence: nil, usage: { input_tokens: 10, output_tokens: 0, cache_read_input_tokens: 5, cache_creation_input_tokens: 1 } } }] +
      blocks.each_with_index.flat_map do |block, index|
        start, deltas =
          case block
          when String then [{ type: "text", text: "" }, block.chars.each_slice(4).map { { type: "text_delta", text: it.join } }]
          when :thinking then [{ type: "thinking", thinking: "", signature: "" }, [{ type: "signature_delta", signature: "sig==" }]]
          else [{ type: "tool_use", id: "tool_1", name: block[:name], input: {} }, [{ type: "input_json_delta", partial_json: JSON.generate(block[:input]) }]]
          end
        [{ type: "content_block_start", index:, content_block: start }, *deltas.map { { type: "content_block_delta", index:, delta: it } }, { type: "content_block_stop", index: }]
      end +
      [{ type: "message_delta", delta: { stop_reason: stop, stop_sequence: nil }, usage: { output_tokens: 7 } }, { type: "message_stop" }]
  end

  def openai(*items, status: "completed", reason: nil)
    output = items.map do |item|
      case item
      when String then { id: "msg_1", type: "message", role: "assistant", status: "completed", content: [{ type: "output_text", text: item, annotations: [] }] }
      when :refusal then { id: "msg_1", type: "message", role: "assistant", status: "completed", content: [{ type: "refusal", refusal: "No." }] }
      else { id: "fc_1", type: "function_call", call_id: "call_1", name: item[:name], arguments: JSON.generate(item[:input]), status: "completed" }
      end
    end
    base = { id: "resp_1", object: "response", created_at: 1, model: "m", output: [], parallel_tool_calls: true, tool_choice: "auto", tools: [], status: "in_progress", error: nil, incomplete_details: nil, instructions: nil, metadata: {}, temperature: 1, top_p: 1 }
    n = 0
    events = [{ type: "response.created", response: base }]
    output.each_with_index do |item, index|
      text = item.dig(:content, 0, :text) or next
      events << { type: "response.output_item.added", output_index: index, item: item.merge(content: [], status: "in_progress") }
      events << { type: "response.content_part.added", output_index: index, content_index: 0, item_id: item[:id], part: { type: "output_text", text: "", annotations: [] } }
      text.chars.each_slice(4) { events << { type: "response.output_text.delta", output_index: index, content_index: 0, item_id: item[:id], delta: it.join, logprobs: [] } }
    end
    done = base.merge(status:, output:, incomplete_details: reason && { reason: }, usage: { input_tokens: 12, input_tokens_details: { cached_tokens: 3, cache_write_tokens: 0 }, output_tokens: 8, output_tokens_details: { reasoning_tokens: 2 }, total_tokens: 20 })
    (events << { type: "response.#{status}", response: done }).each { it[:sequence_number] = (n += 1) }
  end
end

class AITest < Oba::Test
  PORT = serve(FakeProviders.new)
  require "oba/ai/claude"
  require "oba/ai/openai"
  Oba::AI::Claude.instance_variable_set(:@client, Anthropic::Client.new(api_key: "k", base_url: "http://127.0.0.1:#{PORT}", max_retries: 0))
  Oba::AI::OpenAI.instance_variable_set(:@client, OpenAI::Client.new(api_key: "k", base_url: "http://127.0.0.1:#{PORT}/v1", max_retries: 0))

  def setup
    FakeProviders.requests = []
    @original = Oba::AI.method(:provider)
    Oba::AI.define_singleton_method(:provider) { |name| name == :claude ? Oba::AI::Claude : Oba::AI::OpenAI }
  end

  def teardown = Oba::AI.define_singleton_method(:provider, @original)

  def sent(index = -1) = FakeProviders.requests[index][1]

  PROVIDERS = {
    claude: [->(*items, **o) { Script.claude(*items, **o) }, "tool_use"],
    openai: [->(*items, **) { Script.openai(*items) }, nil]
  }.freeze

  def each_provider
    PROVIDERS.each { |name, (script, stop)| yield name, script, ->(tool) { script.(tool, **(stop ? { stop: } : {})) } }
  end

  def chat(name, **options) = Oba::AI.public_send(name, "some-model", **options)

  def test_text_arrives_in_pieces_and_history_grows
    each_provider do |name, script, _|
      FakeProviders.script = [script.("Hello there"), script.("Fine")]
      talk = chat(name, system: "Be kind")
      pieces = []
      answer = talk.ask("Hi") { pieces << it }
      assert_operator pieces.size, :>, 1, name
      assert_equal ["Hello there", "Hello there", :complete], [pieces.join, answer.text, answer.finish]
      assert answer.complete?
      assert_operator answer.usage[:input], :>, 10
      again = chat(name, history: JSON.parse(JSON.generate(talk.history)))
      again.ask("And you?")
      messages = sent["messages"] || sent["input"]
      assert_equal %w[user assistant user], messages.map { it["role"] }
    end
    assert_equal "Be kind", sent(0)["system"]
    assert_equal false, sent["store"]
  end

  def test_tools_run_with_checked_input
    user = create_user
    user.notes.create!(text: "buy milk")
    create_user.notes.create!(text: "milk of somebody else")
    each_provider do |name, script, use|
      FakeProviders.requests.clear
      FakeProviders.script = [use.({ name: "find_notes", input: { text: "milk" } }), script.("You wrote: buy milk")]
      answer = chat(name, tools: [FindNotes.new(user)]).ask("What about milk?")
      assert_equal "You wrote: buy milk", answer.text
      assert_includes JSON.generate(sent), "buy milk"
      refute_includes JSON.generate(sent), "somebody else"
      assert_equal true, sent["tools"][0]["strict"]

      FakeProviders.script = [use.({ name: "find_notes", input: { text: "x" * 50 } }), script.("Sorry")]
      chat(name, tools: [FindNotes.new(user)]).ask("?")
      assert_includes JSON.generate(sent), "The input is wrong"
    end
  end

  def test_tool_rounds_are_limited
    each_provider do |name, _, use|
      FakeProviders.requests.clear
      FakeProviders.script = Array.new(9) { use.({ name: "find_notes", input: { text: "a" } }) }
      talk = chat(name, tools: [FindNotes.new(create_user)], tool_rounds: 2)
      assert_equal :too_many_tools, talk.ask("?").finish
      assert_equal 3, FakeProviders.requests.size
      assert_empty talk.history, "an open tool call would break the next question"
    end
  end

  def test_other_endings
    FakeProviders.script = [Script.claude("No", stop: "refusal"), Script.claude("Half", stop: "max_tokens"), Script.claude("?", stop: "something_new"), Script.openai(:refusal), Script.openai("Half", status: "incomplete", reason: "max_output_tokens")]
    refused = chat(:claude)
    assert_equal :refused, refused.ask("x").finish
    assert_empty refused.history
    assert_equal :cut_off, chat(:claude).ask("x").finish
    assert_equal :cut_off, chat(:claude).ask("x").finish, "an unknown ending is not complete"
    assert_equal :refused, chat(:openai).ask("x").finish
    assert_equal [:cut_off, "Half"], chat(:openai).ask("x").to_h.values_at(:finish, :text)
  end

  def test_typed_data
    fields = Oba::Fields.new { string :title, max: 10; integer :year, optional: true }
    each_provider do |name, script, _|
      FakeProviders.script = [script.('{"title":"Dune","year":1965}'), script.('{"title":"far too long for this"}')]
      answer = chat(name).ask("Which book?", output: fields)
      assert_equal ["Dune", 1965], [answer.data.title, answer.data.year]
      format = (sent["output_config"] || sent["text"])["format"]
      assert_equal %w[title year], format["schema"]["required"]
      assert_nil chat(name).ask("Which?", output: fields).data
    end
  end

  def test_blocks_are_returned_unchanged_and_other_providers_get_only_text
    FakeProviders.script = [Script.claude(:thinking, "One"), Script.claude("Two"), Script.openai("Three")]
    talk = chat(:claude)
    talk.ask("1")
    talk.ask("2")
    thinking = sent["messages"][1]["content"][0]
    assert_equal ["thinking", "sig=="], thinking.values_at("type", "signature")
    chat(:openai, history: talk.history).ask("3")
    assert_equal ["1", "One", "2", "Two", "3"], sent["input"].map { it["content"] }
  end

  def test_the_beta_address_is_used_when_asked
    FakeProviders.script = [Script.claude("Hi")]
    chat(:claude, betas: ["server-side-fallback-2026-07-01"], fallbacks: "default").ask("x")
    path, body, env = FakeProviders.requests.last
    assert_equal "default", body["fallbacks"]
    assert_includes env["HTTP_ANTHROPIC_BETA"], "server-side-fallback"
    assert_equal "/v1/messages", path
  end

  def test_a_visitor_who_leaves_stops_the_answer
    each_provider do |name, script, _|
      FakeProviders.script = [script.("A long answer that nobody reads")]
      talk = chat(name)
      assert_raises(Errno::EPIPE) { talk.ask("x") { raise Errno::EPIPE } }
      assert_empty talk.history
    end
  end

  def test_provider_errors_are_raised
    FakeProviders.script = []
    assert_raises(Anthropic::Errors::APIStatusError) { chat(:claude).ask("x") }
    assert_raises(OpenAI::Errors::APIStatusError) { chat(:openai).ask("x") }
  end
end

class AIInTestsTest < Oba::Test
  def test_apps_write_the_answers_for_their_tests
    ai_answers "Hello", { title: "Dune" }
    talk = Oba::AI.claude("m")
    assert_equal "Hello", talk.ask("Hi").text
    assert_equal "Dune", talk.ask("Book?", output: Oba::Fields.new { string :title }).data.title
    assert_raises(Oba::SetupError) { talk.ask("Again") }
  end
end
