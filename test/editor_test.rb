require_relative "helper"
require "ruby_lsp/internal"

# Talks to a real ruby-lsp, like an editor does. A | in the code is the cursor.
class EditorTest < Minitest::Test
  include Oba

  FOLDER = "/tmp/my-app".freeze
  SERVER = RubyLsp::Server.new(test_mode: true)
  SERVER.global_state.apply_options({ workspaceFolders: [{ uri: "file://#{FOLDER}" }], capabilities: { general: { positionEncodings: ["utf-16"] } } })
  SERVER.load_addons(include_project_addons: false)
  raise RubyLsp::Addon.addons.find(&:error?).errors_details if RubyLsp::Addon.addons.any?(&:error?)
  Minitest.after_run { SERVER.run_shutdown }

  def request(method, file, code)
    before, after = code.split("|", 2)
    @id = @id.to_i + 1
    uri = URI("file://#{FOLDER}/#{file}")
    SERVER.process_message({ method: "textDocument/didOpen", params: { textDocument: { uri:, text: before + after, version: @id, languageId: "ruby" } } })
    position = { line: before.count("\n"), character: before.lines.last.to_s.chomp.length }
    position[:character] = 0 if before.end_with?("\n")
    SERVER.process_message({ id: @id, method:, params: { textDocument: { uri: }, position:, context: {} } })
    result = SERVER.pop_response
    result = SERVER.pop_response until result.is_a?(RubyLsp::Result) || result.is_a?(RubyLsp::Error)
    flunk(result.message) if result.is_a?(RubyLsp::Error)
    result.response
  end

  def items(file, code) = request("textDocument/completion", file, code).to_a.select { it.attributes[:labelDetails]&.attributes == { description: "oba" } }
  def suggest(file, code) = items(file, code).map(&:label)
  def hover(file, code) = request("textDocument/hover", file, code)&.contents&.value.to_s

  def test_every_file_has_its_own_words
    page = suggest("web/notes/page.rb", "a|\n")
    assert_includes page, "load"
    refute_includes page, "run"
    refute_includes page, "input"
    assert_includes suggest("web/notes/post.rb", "a|\n"), "input"
    assert_includes suggest("api/notes/get.rb", "a|\n"), "status"
    assert_includes suggest("web/notes/live/get.rb", "kind :live\nl|\n"), "listen"
    assert_includes suggest("api/mcp/post.rb", "kind :mcp\nt|\n"), "tools"
    assert_includes suggest("api/mcp/post.rb", "kind :mcp\ntools do\n  c|\nend\n"), "current_user"
    assert_includes suggest("app.rb", "Oba.app do\n  d|\nend\n"), "describe"
    assert_equal ["table"], suggest("app.rb", "Oba.app do\n  admin at: \"/admin\" do\n    t|\n  end\nend\n")
    assert_includes suggest("test/notes_test.rb", "class A < Oba::Test\n  def test_a\n    a|\n  end\nend\n"), "assert_redirect"
    assert_includes suggest("jobs/hello.rb", "class Hello < Oba::Job\n  def call\n    s|\n  end\nend\n"), "send_mail"
    assert_empty suggest("models/note.rb", "class Note < ActiveRecord::Base\n  a|\nend\n")
    assert_empty suggest("../elsewhere/web/page.rb", "a|\n")
  end

  def test_blocks_change_the_words
    fields = suggest("web/notes/post.rb", "input do\n  s|\nend\n")
    assert_includes fields, "string"
    refute_includes fields, "access"
    code = suggest("web/notes/post.rb", "run do\n  3.times do\n    c|\n  end\nend\n")
    assert_includes code, "current_user"
    refute_includes code, "limit"
    refute_includes suggest("api/notes/post.rb", "run do\n  r|\nend\n"), "redirect"
  end

  def test_own_fields
    code = "input do\n  string :text, max: 5\n  integer :count\nend\n\nrun do\n  %s\nend\n"
    assert_equal %w[text count], suggest("web/notes/post.rb", code % "input.|")
    assert_equal %w[text count], suggest("web/notes/post.rb", code % "puts(input.t|)")
    assert_equal %w[text count], suggest("web/notes/post.rb", code % "x = input.|\n  y = 1")
    assert_equal %w[id], suggest("web/notes/_id/page.rb", "load do\n  params.|\nend\n")
    assert_includes hover("web/notes/post.rb", code % "input.te|xt"), "string :text, max: 5"
  end

  def test_symbols_and_options
    items = items("web/notes/page.rb", "access :us|\n")
    assert_equal %w[:public :user :guest :verified :recent], items.map(&:label)
    range = items.first.text_edit.range
    assert_equal [7, 10], [range.start.character, range.end.character], "writes over the colon too"
    assert_equal %w[:ip :user :email], suggest("web/login/post.rb", "limit 5, per: 60, by: :e|\n\ninput do\n  string :email\nend\n")
    assert_includes suggest("api/notes/get.rb", "show count: :in|\n"), ":integer?"
    assert_equal "by:", suggest("web/notes/post.rb", "limit 5, per: 60, b|\n").first
    assert_equal "required:", suggest("web/notes/post.rb", "input do\n  string :text, r|\nend\n").first
  end

  def test_letters_that_take_more_space
    range = items("web/notes/page.rb", "x = \"😀é\"; access :us|\n").first.text_edit.range
    assert_equal [18, 21], [range.start.character, range.end.character]
  end

  def test_explanations
    assert_includes hover("web/notes/page.rb", "acc|ess :user\n"), "Who can open this route"
    assert_includes hover("web/notes/post.rb", "run do\n  current_us|er.notes\nend\n"), "logged-in user"
    refute_includes hover("web/notes/post.rb", "run do\n  book.lim|it(5)\nend\n"), "oba"
  end

  # The list for the editor is written by hand, so this compares it with the real methods.
  def test_the_words_exist
    words = RubyLsp::Oba::Words
    on_class = { Page => %i[ROUTE SHOW LOAD PAGE], Action => %i[ROUTE INPUT RUN], JSON => %i[ROUTE INPUT SHOW RUN STATUS], Endpoint => %i[INPUT RUN],
      LiveStream => %i[LISTEN], WebSocket => %i[LISTEN RECEIVE], Oba::MCP => %i[MCP], Payments::Webhook => %i[PAYMENTS], Shared => %i[SHOW LOAD], Job => %i[JOB], AI::Tool => %i[TOOL INPUT] }
    in_code = { Page => %i[HELPERS VISITOR REQUEST REDIRECT], Action => %i[SENT REDIRECT], JSON => %i[SENT], Endpoint => %i[ENDPOINT SENT], WebSocket => %i[SOCKET],
      Shared => %i[HELPERS VISITOR], Job => %i[HELPERS], App => %i[APP], Admin => %i[ADMIN], Fields => %i[FIELDS], Oba::Test => %i[TEST] }
    on_class.each { |klass, lists| lists.flat_map { words.const_get(it).keys }.each { |word| assert klass.respond_to?(word, true), "#{klass}: #{word}" } }
    in_code.each { |klass, lists| lists.flat_map { words.const_get(it).keys }.each { |word| assert klass.method_defined?(word) || klass.private_method_defined?(word), "#{klass}##{word}" } }
  end

  def test_no_word_is_missing
    words = RubyLsp::Oba::Words
    assert_empty Helpers.private_instance_methods(false) - words::HELPERS.keys
    assert_empty RouteFile::KINDS.keys.map(&:to_s) - words::SYMBOLS["kind"]
    assert_empty (Auth::METHODS + Login::BUILT_IN.keys).map(&:to_s) - words::SYMBOLS["login"]
    assert_empty Payments::BUILT_IN.keys.map(&:to_s) - words::SYMBOLS["payments"]
    assert_empty Access::SIMPLE.map(&:to_s) - words::SYMBOLS["access"]
    assert_empty Fields::OPTIONS.map(&:to_s) - words::OPTIONS.values_at(*words::FIELDS.keys).flatten
    assert_empty Show::TYPES.map(&:to_s) - words::TYPES
    asserts = Oba::Test.instance_methods(false).grep(/\Aassert_/)
    assert_empty asserts - words::TEST.keys
  end

  def test_what_is_inserted_is_ruby
    words = RubyLsp::Oba::Words
    lists = words.constants.map { words.const_get(it) }.grep(Hash).select { it.values.first.is_a?(Array) && it.values.first.size == 2 && it.keys.first.is_a?(Symbol) }
    lists.flat_map(&:values).each do |insert, about|
      next unless about.is_a?(String) && insert.is_a?(String) && about.include?(" ")
      code = insert.gsub(/\$\{\d+\|(\w+)[^}]*\|\}/, '\1').gsub(/\$\{\d+:([^}]*)\}/, '\1').gsub(/\$\d/, "")
      code = code.sub(/\Ashow \z/, "show")
      assert_empty Prism.parse(code).errors, code
    end
  end
end
