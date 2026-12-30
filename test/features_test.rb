require_relative "helper"

class JobsTest < Oba::Test
  Jobs = Oba::Jobs

  def setup = CountJob.total = 0

  def test_jobs_run_once_and_disappear
    CountJob.later(2)
    CountJob.in(60, 100)
    assert_equal 1, run_jobs
    assert_equal 2, CountJob.total
    assert_equal [[CountJob, 100]], jobs
  end

  def test_a_job_is_undone_with_its_transaction
    ActiveRecord::Base.transaction { CountJob.later(1); raise ActiveRecord::Rollback }
    assert_empty jobs
  end

  def test_arguments_must_survive_json
    assert_raises(ArgumentError) { CountJob.later({ name: "x" }) }
    assert_raises(ArgumentError) { CountJob.later(Time.now) }
  end

  def test_failed_jobs_wait_then_give_up_and_can_run_again
    CountJob.later(-1)
    run_jobs
    row = Oba::Database::QueuedJob.first
    assert_nil row[:failed_at]
    assert_operator row[:run_at], :>, Time.now + 5
    Oba::Database::QueuedJob.update_all(run_at: Time.now - 1)
    run_jobs
    assert_equal 1, Jobs.failed.count
    assert_match "bad number", Jobs.failed.first[:error]
    Jobs.retry_failed(row[:id])
    assert_equal 1, Jobs.waiting.count
  end

  # `oba new --login none` makes no tables for logins, and the worker must not look for them.
  def test_cleaning_without_users
    app = Oba.app!
    app.define_singleton_method(:user_model?) { false }
    asked = []
    ActiveSupport::Notifications.subscribed(->(*, event) { asked << event[:sql] }, "sql.active_record") { Oba::Auth.clean }
    assert_empty asked
  ensure
    app.singleton_class.remove_method(:user_model?)
  end

  def test_a_job_of_a_dead_worker_is_taken_over
    CountJob.later(1)
    Oba::Database::QueuedJob.update_all(locked_at: Time.now, locked_by: "other")
    assert_equal 0, run_jobs
    Oba::Database::QueuedJob.update_all(locked_at: Time.now - Jobs::STALE - 1)
    assert_equal 1, run_jobs
  end

  def test_schedules_add_one_job_when_due
    worker = Jobs.new(threads: 0)
    now = Time.now
    worker.run_schedules(now)
    assert_empty jobs
    3.times { worker.run_schedules(now + 24 * 3600 + 60) }
    assert_equal [[CountJob, 1]], jobs
  end
end

class MailTest < Oba::Test
  def deliver(**options) = Oba.send_mail("hello", to: "a@example.com", subject: "Hello", **options)

  def test_a_job_sends_props_to_svelte
    Greet.later("Ada")
    run_jobs
    assert_equal ["hello", "a@example.com", "Hello"], emails.last.to_h.values_at(:template, :to, :subject)
    assert_equal({ name: "Ada", link: "#{Oba.site.url}/x" }, emails.last.props)
  end

  def test_records_and_missing_files_are_refused
    assert_raises(ArgumentError) { deliver(user: create_user) }
    assert_raises(ArgumentError) { deliver(people: [{ user: create_user }]) }
    assert_raises(ArgumentError) { Oba.send_mail("hello", to: "", subject: "x") }
    assert_raises(Oba::SetupError) { Oba.send_mail("nothing", to: "a@example.com", subject: "x") }
    assert_empty emails
  end

  def test_plain_text_is_made_from_the_html
    text = Oba::Mail.send(:plain, %(<p>Hello\n &lt;b&gt;Ada</p><p><a class="x" href="https://a.example/x">Open</a></p>))
    assert_equal "Hello <b>Ada\nOpen: https://a.example/x", text
  end

  def test_a_subject_cant_add_headers
    message = Oba::Mail::Message.new(to: "a@example.com", from: "b@example.com", subject: "Hi\r\nBcc: evil@example.com", html: "<p>x</p>", text: "x")
    built = Oba::Mail.send(:build, message)
    assert_nil built.bcc
    assert_equal 2, built.parts.size
  end
end

class CacheTest < Oba::Test
  def test_values_are_kept_until_they_expire
    calls = 0
    2.times { assert_equal({ "a" => [1, nil] }, Oba.cache.fetch("k") { calls += 1; { a: [1, nil] } }) }
    assert_equal 1, calls
    2.times { assert_nil Oba.cache.fetch("nil") { calls += 1; nil } }
    assert_equal 2, calls
    Oba.cache.set("short", 1, expires_in: -1)
    assert_nil Oba.cache.get("short")
    Oba.cache.delete("k")
    assert_nil Oba.cache.get("k")
  end
end

class RateLimitTest < Oba::Test
  def test_the_window_starts_again
    assert_nil Oba::RateLimit.hit("a", 2, 60)
    assert_nil Oba::RateLimit.hit("a", 2, 60)
    assert_in_delta 60, Oba::RateLimit.hit("a", 2, 60), 2
    assert_nil Oba::RateLimit.hit("b", 2, 60)
    return if Oba.settings.redis_url
    Oba::Database::Limit.update_all(resets_at: Time.now.to_i - 1)
    assert_nil Oba::RateLimit.hit("a", 2, 60)
  end
end

class StorageTest < Oba::Test
  def test_files_and_signed_links
    Oba.storage.put("a/hello.txt", "hi")
    assert_equal "hi", Oba.storage.get("a/hello.txt")
    assert_nil Oba.storage.get("a/nothing.txt")
    link = Oba.storage.url("a/hello.txt").delete_prefix(Oba.site.url)
    assert_equal "hi", visit(link)
    assert_equal "attachment", response["content-disposition"], "text could be HTML, so it is downloaded"
    visit(link.sub("hello", "other"))
    assert_status 404
    visit(link.sub(/ends=\d+/, "ends=#{Time.now.to_i + 999}"))
    assert_status 404
    visit(Oba.storage.url("a/hello.txt", expires_in: -1).delete_prefix(Oba.site.url))
    assert_status 404
  end

  def test_keys_cant_leave_the_folder
    ["../x", "/etc/passwd", "a/../../x", "", "a//b", "a\0b", "a/.."].each do |key|
      assert_raises(ArgumentError, key.inspect) { Oba.storage.get(key) }
    end
  end
end

class AdminTest < Oba::Test
  def admin = login(create_user(role: "admin"))
  def form(path, input) = @browser.post(path, input, @headers).then { @response = it }

  def test_only_admins_get_in
    visit "/admin"
    assert_redirect "/login"
    login create_user
    visit "/admin/users"
    assert_status 403
    form "/admin/users/1/delete", {}
    assert_status 403
  end

  def test_list_search_and_sort
    admin
    note = create_user.notes.create!(text: "100% <b>wool</b>")
    create_user.notes.create!(text: "1000 things")
    assert_includes visit("/admin"), "Notes"
    page = visit("/admin/notes?q=100%25")
    assert_includes page, "&lt;b&gt;wool"
    refute_includes page, "1000 things", "% must be plain text in a search"
    assert_status 200
    visit "/admin/notes?sort=nonsense"
    assert_status 200
    visit "/admin/notes/#{note.id}"
    assert_status 200
    %w[/admin/sessions /admin/notes/0 /admin/notes/x].each { |path| visit(path); assert_status 404 }
  end

  def test_records_link_to_each_other
    admin
    ada = create_user(email: "ada@example.com")
    ada.notes.create!(text: "Mine")
    create_user.notes.create!(text: "Other")
    page = visit("/admin/notes")
    assert_includes page, %(<a href="/admin/users/#{ada.id}">ada@example.com</a>)
    assert_includes visit("/admin/users/#{ada.id}"), %(<a href="/admin/notes?user_id=#{ada.id}">1</a>)
    page = visit("/admin/notes?user_id=#{ada.id}")
    assert_includes page, "Mine"
    refute_includes page, "Other"
    %w[0 x].each { |id| visit("/admin/notes?user_id=#{id}"); assert_status 404 }
  end

  def test_an_app_without_a_login_page_gets_one
    create_user(email: "boss@example.com", password: "a long password", role: "admin")
    create_user(email: "ada@example.com", password: "a long password")
    Oba.app!.define_singleton_method(:login_page?) { false }
    visit "/admin/notes"
    assert_redirect "/admin/login"
    [%w[boss@example.com wrong], ["ada@example.com", "a long password"], ["nobody@example.com", "x"]].each do |email, password|
      form "/admin/login", { email:, password: }
      assert_status 422
      assert_includes response.body, "The email or password is wrong"
    end
    form "/admin/login", { email: "Boss@example.com ", password: "a long password" }
    assert_redirect "/admin/notes"
    visit "/admin/notes"
    assert_status 200
    form "/admin/logout", {}
    assert_redirect "/admin/login"
    visit "/admin"
    assert_status 303
  ensure
    Oba.app!.singleton_class.remove_method(:login_page?)
  end

  def test_guessing_an_admin_password_is_limited
    Oba::RateLimit.on_in_tests = true
    Oba.app!.define_singleton_method(:login_page?) { false }
    6.times { form "/admin/login", { email: "boss@example.com", password: "wrong" } }
    assert_status 429
  ensure
    Oba::RateLimit.on_in_tests = false
    Oba.app!.singleton_class.remove_method(:login_page?)
  end

  def test_an_admin_cant_lock_themselves_out
    me = admin
    form "/admin/users/#{me.id}", { email: me.email, role: "user" }
    assert_status 422
    form "/admin/users/#{me.id}/delete", {}
    assert_status 422
    assert_equal "admin", me.reload.role
  end

  def test_ending_all_logins_of_a_user
    admin
    ada = create_user
    Oba::Auth.create_api_token(ada, name: "phone")
    form "/admin/users/#{ada.id}/logout", {}
    assert_status 303
    assert_equal 0, Oba::Database::APIToken.where(user_id: ada.id).count
    form "/admin/notes/1/logout", {}
    assert_status 404
  end

  def test_a_link_from_a_svelte_page_loads_the_panel_as_a_new_page
    get "/admin"
    assert_status 409
    assert_equal "/admin", response["x-inertia-location"]
  end

  def test_only_named_columns_can_change
    me = admin
    form "/admin/users/#{me.id}", { email: "new@example.com", role: "admin", password_hash: "x" }
    assert_status 303
    assert_equal "new@example.com", me.reload.email
    assert_nil me.password_hash
    other = create_user
    form "/admin/users/#{other.id}", { email: "new@example.com", role: "user" }
    assert_status 422
  end

  def test_delete_and_jobs
    admin
    note = create_user.notes.create!(text: "x")
    form "/admin/notes/#{note.id}/delete", {}
    assert_status 303
    assert_nil Note.find_by(id: note.id)
    id = CountJob.later(5)
    Oba::Database::QueuedJob.update_all(failed_at: Time.now, error: "boom")
    assert_includes visit("/admin"), "boom"
    form "/admin/jobs/#{id}/retry", {}
    assert_equal 1, Oba::Jobs.waiting.count
  end
end

class CheckTest < Oba::Test
  def test_values_inside_sql_are_found
    good = ['sql("SELECT 1 WHERE id = ?", id)', "where(id: params.id)", 'where("text LIKE ?", "%#{x}%")', 'redirect "/notes/#{id}"']
    bad = ['sql("SELECT * WHERE id = #{id}")', 'Note.where("a = #{x}")', 'user.notes.order("a " + x)', 'where.not("a = #{x}")']
    good.each { assert_empty Oba::Check.sql_in(it), it }
    bad.each { refute_empty Oba::Check.sql_in(it), it }
  end
end
