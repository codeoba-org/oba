require_relative "helper"

# Not inside a transaction, because a copy only holds what is saved.
class BackupTest < Minitest::Test
  Backup = Oba::Backup

  def test_copy_and_restore
    user = User.create!(email: "backup@example.com")
    key = Backup.make
    assert_equal key, Backup.list.first
    if Oba::Database.sqlite?
      target = "/tmp/oba-restored-#{Process.pid}.db"
      Backup.restore(key, target)
      emails = SQLite3::Database.new(target).execute("SELECT email FROM users").flatten
      assert_raises(Oba::SetupError) { Backup.restore(key, target) }
    else
      target = "oba_restored_test"
      Oba::Database.execute("DROP DATABASE IF EXISTS #{target}")
      Backup.restore(key, target)
      emails = PG.connect(Oba.settings.database_url.sub(%r{/[^/]*\z}, "/#{target}")).then { |db| db.exec("SELECT email FROM users").column_values(0).tap { db.close } }
    end
    assert_equal ["backup@example.com"], emails
  ensure
    user&.destroy
    FileUtils.rm_f(target) if target&.start_with?("/")
    Oba::Database.execute("DROP DATABASE IF EXISTS #{target}") if target && !target.start_with?("/")
  end

  def test_old_copies_are_removed
    store = Oba::Storage::Disk.new("/tmp/oba-old-#{Process.pid}")
    start = Date.new(2026, 3, 1)
    40.times { |i| store.put("backups/#{start + i}-030000.db.gz", "x") }
    store.put("backups/#{start + 39}-120000.db.gz", "x")
    store.put("backups/notes.txt", "mine")
    Backup.clean(store)
    left = store.list("backups/").map { File.basename(it) }
    assert_includes left, "notes.txt"
    assert_includes left, "2026-04-09-120000.db.gz"
    refute_includes left, "2026-04-09-030000.db.gz"
    assert_equal 7, left.grep(/2026-04-0[3-9]/).size
    assert_equal 2, left.size - 8, "four weeks, of which the days already cover two"
  ensure
    FileUtils.rm_rf("/tmp/oba-old-#{Process.pid}")
  end

  def test_a_failure_is_emailed_to_admins
    admin = User.create!(email: "boss@example.com", role: "admin")
    Oba::Mail.deliveries.clear
    original = Backup.method(:make)
    Backup.define_singleton_method(:make) { raise "disk <full>" }
    assert_raises(RuntimeError) { Backup::Daily.new.call }
    assert_equal "boss@example.com", Oba::Mail.deliveries.first.to
    assert_includes Oba::Mail.deliveries.first.text, "disk <full>"
  ensure
    Backup.define_singleton_method(:make, original)
    admin&.destroy
  end
end
