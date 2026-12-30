require_relative "helper"

class FieldsTest < Minitest::Test
  def parse(input, **options, &block) = Oba::Fields.new(&block).parse(input, **options)

  def test_undeclared_input_is_dropped
    values, errors = parse({ "text" => "a", "admin" => true }) { string :text }
    assert_empty errors
    assert_equal({ text: "a" }, values.to_h)
    assert_raises(NoMethodError) { values.admin }
  end

  def test_required_and_length
    fields = proc { string :text, required: true, min: 2, max: 4 }
    assert_match(/required/, parse({}, &fields).last[:text])
    assert_match(/required/, parse({ "text" => "   " }, &fields).last[:text])
    assert_match(/at least 2/, parse({ "text" => "a" }, &fields).last[:text])
    assert_match(/at most 4/, parse({ "text" => "abcde" }, &fields).last[:text])
    assert_empty parse({ "text" => "abc" }, &fields).last
  end

  def test_numbers
    fields = proc { integer :n, min: 1, max: 5 }
    assert_equal 3, parse({ "n" => "3" }, &fields).first.n
    ["3.5", "3; DROP", "0x1", "9" * 40, [1], { "a" => 1 }].each { |bad| assert parse({ "n" => bad }, &fields).last[:n], bad.inspect }
    assert parse({ "n" => 6 }, &fields).last[:n]
  end

  def test_strings_reject_other_types_and_null_bytes
    fields = proc { string :s }
    [["a"], { "a" => 1 }, "a\0b", "\xff"].each { |bad| assert parse({ "s" => bad }, &fields).last[:s], bad.inspect }
  end

  def test_booleans_dates_and_times
    values, errors = parse({ "a" => "on", "d" => "2026-12-29", "t" => "2026-12-29T10:30", "z" => "2026-12-29T10:30:00+03:00" }) { boolean :a; boolean :b; date :d; time :t; time :z }
    assert_empty errors
    assert_equal [true, false, Date.new(2026, 12, 29), Time.utc(2026, 12, 29, 10, 30), Time.utc(2026, 12, 29, 7, 30)], [values.a, values.b, values.d, values.t, values.z]
    assert parse({ "d" => "2026-13-45" }) { date :d }.last[:d]
  end

  def test_choices_defaults_lists_and_objects
    assert parse({ "s" => "x" }) { string :s, in: %w[a b] }.last[:s]
    assert_equal "a", parse({}) { string :s, default: "a" }.first.s
    values, = parse({ "tags" => %w[a b], "at" => { "city" => "Izmir" }, "rows" => { "0" => { "n" => "1" } } }) do
      list :tags, of: :string
      object(:at) { string :city }
      list(:rows) { integer :n }
    end
    assert_equal [%w[a b], "Izmir", 1], [values.tags, values.at.city, values.rows.first.n]
    assert parse({ "tags" => ["a"] * 1001 }) { list :tags, of: :string }.last[:tags]
  end

  def test_values_never_print_what_they_hold
    refute_includes parse({ "password" => "hunter22" }) { string :password }.first.inspect, "hunter22"
  end

  def test_dump_only_sends_listed_fields
    user = Struct.new(:id, :email, :password_hash).new(1, "a@b.c", "secret")
    fields = Oba::Fields.new { object(:user) { integer :id; string :email } }
    assert_equal({ user: { id: 1, email: "a@b.c" } }, fields.dump({ user: }))
  end

  def test_dump_reports_mistakes_with_their_place
    fields = Oba::Fields.new { list(:notes) { integer :id } }
    error = assert_raises(Oba::Fields::DumpError) { fields.dump({ notes: [{ id: 1 }, { id: "2" }] }) }
    assert_match(/notes\[1\]\.id should be integer, but it is String/, error.message)
    assert_match(/missing/, assert_raises(Oba::Fields::DumpError) { fields.dump({}) }.message)
    assert_match(/too large/, assert_raises(Oba::Fields::DumpError) { fields.dump({ notes: [{ id: 2**60 }] }) }.message)
  end

  def test_typescript
    fields = Oba::Fields.new { object(:note) { integer :id; string :kind, in: %w[a b]; time :at, optional: true }; list :tags, of: :string }
    ts = fields.to_typescript
    assert_includes ts, "id: number"
    assert_includes ts, 'kind: "a" | "b"'
    assert_includes ts, "at: string | null"
    assert_includes ts, "tags: Array<string>"
  end
end
