require_relative "helper"

class ShowTest < Oba::Test
  include Oba::Show::Words

  def fields(**shape) = Oba::Show.new("web/x/page.rb", shape).fields
  def wrong(message, **shape) = assert_match(message, assert_raises(Oba::SetupError) { fields(**shape) }.message)

  def test_names_and_the_database_decide_the_types
    note = create_user(email: "ada@example.com").notes.create!(text: "hi")
    shown = fields(notes: [:id, :text], note: [:text, user: [:email, verified: :boolean]])
    assert_equal({ notes: [{ id: note.id, text: "hi" }], note: { text: "hi", user: { email: "ada@example.com", verified: true } } },
      shown.dump({ notes: Note.all, note: }))
    assert_includes fields(user: [:verified_at, :email]).to_typescript, "verified_at: string | null\n    email: string\n"
  end

  def test_other_values
    shown = fields(count: :integer, about: :string?, tags: [:string], totals: { today: :integer }, days: [{ name: :string }], latest: many(Note, :text), owner: one(User, :email, optional: true))
    data = { count: 1, about: nil, tags: ["a"], totals: { today: 2 }, days: [{ name: "Mon" }], latest: [], owner: nil }
    assert_equal data, shown.dump(data)
    assert_raises(Oba::Fields::DumpError) { shown.dump(data.merge(count: nil)) }
  end

  def test_mistakes_are_explained
    wrong(/User has no column `nme`/, user: [:nme])
    wrong(/no model for `latest`/, latest: [:id, :text])
    wrong(/is not a type/, title: :text)
    wrong(/is not a type/, title: "string")
  end
end

class RouteFileTest < Oba::Test
  def load(text, usual = Oba::Page)
    file = "web/tmp_route_test.rb"
    File.write(Oba.app!.path(file), text)
    Oba::RouteFile.load(file, usual)
  ensure
    File.delete(Oba.app!.path(file))
  end

  def test_names_in_a_file_are_the_apps_own
    page = load("LIMIT = 3\nload { [JSON, LIMIT, helper] }\ndef helper = 4\n")
    assert_equal [::JSON, 3, 4], page.allocate.load
    refute Object.const_defined?(:LIMIT)
  end

  def test_mistakes_name_the_file_and_the_line
    error = assert_raises(NameError) { load("access :public\nsohw a: :string\n") }
    assert_match "tmp_route_test.rb", error.message
    assert_match(/tmp_route_test.rb:2/, error.backtrace.first)
    assert_match(/unknown kind/, assert_raises(Oba::SetupError) { load("kind :strem\n") }.message)
    form = load("access :public\n", Oba::Action)
    route = Oba::Router::Route.new(file: "web/x/post.rb", method: "POST", pattern: "/x")
    assert_match(/has no `run do/, assert_raises(Oba::SetupError) { form.check!(route) }.message)
  end

  def test_shared_and_sitemap_may_be_empty
    assert_equal({}, load("# nothing yet\n", Oba::Shared).allocate.load)
    assert_nil load("load do\nend\n", Oba::Sitemap).new.load
  end

  def test_rules_in_a_model_are_shown_beside_the_field
    login create_user
    get "/notes/new"
    post "/notes", { text: "forbidden" }
    assert_invalid :text, "Text is reserved"
  end

  def test_rules_in_a_model_are_translated
    login create_user
    { "tr" => "Not kullanılamaz", "de" => "Text is reserved" }.each do |language, message|
      @browser.set_cookie "locale=#{language}"
      get "/notes/new"
      post "/notes", { text: "forbidden" }
      assert_invalid :text, message
    end
  end

  def test_turkish_has_every_message_of_a_model_rule
    I18n.t("errors.messages", locale: :en) # loads the files
    theirs = I18n.backend.translations[:en][:errors][:messages].keys
    ours = I18n.backend.translations[:tr][:errors][:messages].keys
    assert_empty theirs - ours
  end
end

# Not inside a transaction, because migrations make their own.
class MigrationTest < Minitest::Test
  DB = Oba::Database

  def setup
    @folder = Dir.mktmpdir
    DB.files.each { FileUtils.cp(File.join(DB.folder, it), @folder) }
    folder = @folder
    @original = DB.method(:folder)
    DB.define_singleton_method(:folder) { folder }
  end

  def teardown
    DB.undo while DB.applied.last.to_s.start_with?("2099")
    DB.define_singleton_method(:folder, @original)
    FileUtils.rm_rf(@folder)
  end

  def write(name, text) = File.write(File.join(@folder, "2099010100000#{name}.rb"), text)

  def test_run_and_undo
    write "1_a", "create_table(:things) { |t| t.string :name }\n"
    write "2_b", "add_column :things, :size, :integer\n"
    assert_equal 2, DB.pending.size
    DB.migrate
    assert_empty DB.pending
    assert_equal %w[id name size], ActiveRecord::Base.with_connection { it.columns(:things).map(&:name) }
    assert_equal "20990101000002_b.rb", DB.undo
    assert_equal ["20990101000002_b.rb"], DB.pending
  end

  def test_a_broken_migration_leaves_nothing_behind
    write "1_a", "create_table(:things) { |t| t.string :name }\nadd_colum :things, :x, :string\n"
    error = assert_raises(Oba::SetupError) { DB.migrate }
    assert_match(/20990101000001_a.rb:2/, error.message)
    refute ActiveRecord::Base.with_connection { it.table_exists?(:things) }
    assert_equal 1, DB.pending.size
  end

  def test_changing_a_column_keeps_the_rows_that_point_to_the_table
    user = User.create!(email: "keep@example.com")
    user.notes.create!(text: "still here")
    write "1_a", "change_column_null :users, :role, true\nchange_column_default :users, :role, from: \"user\", to: \"member\"\n"
    DB.migrate
    assert_equal 1, user.notes.count
    DB.undo
    assert_equal 1, user.notes.count
    user.destroy!
    assert_equal 0, Note.where(user_id: user.id).count, "foreign keys work again"
  ensure
    user&.destroy if user&.persisted?
  end
end
