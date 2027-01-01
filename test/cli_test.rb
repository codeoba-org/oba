require_relative "helper"
require "tmpdir"
require "open3"
require "pty"
require "io/console"

class CLITest < Minitest::Test
  EXE = File.expand_path("../exe/oba", __dir__)

  def oba(*args, chdir: Dir.pwd)
    out, status = Open3.capture2e({ "NO_COLOR" => "1", "OBA_ENV" => nil, "DATABASE_URL" => nil }, RbConfig.ruby, EXE, *args, chdir:)
    [out, status.success?]
  end

  def test_every_kind_of_new_app_is_complete
    Dir.mktmpdir do |folder|
      %w[sqlite postgres].product(["none", "password", "magic_link", "google", "github", "password,magic_link,google,github"]).each_with_index do |(database, login), i|
        out, ok = oba("new", "app#{i}", "--yes", "--database", database, "--login", login, "--name", 'The "Best" App', "--no-install", chdir: folder)
        assert ok, out
        files = Dir.glob("#{folder}/app#{i}/**/*", File::FNM_DOTMATCH).select { File.file?(it) }
        assert files.any? { it.end_with?("/.gitignore") }
        assert files.any? { it.end_with?("/.rubocop.yml") }
        files.each do |file|
          text = File.binread(file)
          refute_includes text, "<%=" unless file.end_with?(".erb")
          assert RubyVM::InstructionSequence.compile(text), file if file.end_with?(".rb")
          JSON.parse(text) if file.end_with?("package.json")
        end
        assert_equal login != "none", File.exist?("#{folder}/app#{i}/models/user.rb")
        assert_equal login.match?(/google|github/), File.exist?("#{folder}/app#{i}/web/login/_provider/get.rb")
        next if login == "none"
        %w[google github].each { assert_equal login.include?(it), File.read("#{folder}/app#{i}/web/login/page.svelte").include?("/login/#{it}") }
      end
    end
  end

  def test_an_api_app_has_emails_but_no_pages
    Dir.mktmpdir do |folder|
      out, ok = oba("new", "shop", "--yes", "--api", "--no-install", chdir: folder)
      assert ok, out
      files = Dir.glob("**/*", base: "#{folder}/shop")
      assert_includes files, "api/login/post.rb"
      assert_equal %w[mail/layout.svelte mail/reset_password.svelte mail/verify.svelte], files.grep(/svelte\z/).sort
      assert_empty files.grep(/^web/)
      Dir["#{folder}/shop/**/*.rb"].each { assert RubyVM::InstructionSequence.compile(File.read(it)), it }
      out, ok = oba("new", "other", "--yes", "--api", "--login", "google", "--no-install", chdir: folder)
      refute ok
      assert_includes out, "--login"
    end
  end

  def test_add_writes_what_fits_the_app
    Dir.mktmpdir do |folder|
      { "site" => "web/ask/page.svelte", "shop" => "api/ask/post.rb" }.each do |name, ask|
        app = "#{folder}/#{name}"
        assert oba("new", name, "--yes", "--no-install", *("--api" if name == "shop"), chdir: folder).last
        [%w[stripe], %w[ai], %w[mcp], %w[mail invoice]].each do |what|
          out, ok = oba("add", *what, chdir: app)
          assert ok, out
        end
        assert_path_exists "#{app}/#{ask}"
        assert_path_exists "#{app}/ai/search_notes.rb"
        assert_path_exists "#{app}/api/mcp/post.rb"
        assert_path_exists "#{app}/migrations/20260101000010_create_payment_tables.rb"
        Dir["#{app}/**/*.rb"].each { assert RubyVM::InstructionSequence.compile(File.read(it)), it }
      end
      assert_path_exists "#{folder}/site/web/pricing/page.svelte"
      out, ok = oba("add", "polar", chdir: "#{folder}/site")
      refute ok, "both use the same files"
      assert_includes out, "Nothing was changed"
      assert_path_exists "#{folder}/shop/api/billing/get.rb"
      assert_path_exists "#{folder}/shop/mail/invoice.svelte"
      refute_path_exists "#{folder}/shop/web"
      out, ok = oba("add", "page", "blog", chdir: "#{folder}/shop")
      refute ok
      assert_includes out, "oba add api blog"
    end
  end

  def test_add_skills_for_agents
    Dir.mktmpdir do |folder|
      assert oba("new", "shop", "--yes", "--no-install", chdir: folder).last
      out, ok = oba("add", "skills", chdir: "#{folder}/shop")
      assert ok, out
      %w[.claude .agents].product(%w[oba oba-review oba-launch]).each do |agent, skill|
        text = File.read("#{folder}/shop/#{agent}/skills/#{skill}/SKILL.md")
        assert_match(/\A---\nname: #{skill}\ndescription: .{100,1024}\n---\n/, text)
      end
      File.delete("#{folder}/shop/.claude/skills/oba/SKILL.md")
      out, ok = oba("add", "skills", chdir: "#{folder}/shop")
      refute ok
      assert_includes out, "Nothing was changed"
      refute_path_exists "#{folder}/shop/.claude/skills/oba/SKILL.md"
    end
  end

  # Answers the questions like a person: waits for a text on the screen, then presses keys.
  def type_into(*command, chdir:, **answers)
    screen = +""
    PTY.spawn({ "NO_COLOR" => "1", "TERM" => "xterm" }, RbConfig.ruby, EXE, *command, chdir:) do |output, input, pid|
      output.winsize = [50, 80]
      read = -> { screen << output.readpartial(4096).force_encoding("UTF-8") if output.wait_readable(15) or flunk("Nothing happened after:\n#{screen}") }
      answers.each do |text, keys|
        read.call until screen.scrub.include?(text.to_s)
        screen.clear
        input.write(keys)
      end
      loop { read.call }
    rescue Errno::EIO, EOFError # how a terminal says that the program has ended
      Process.wait(pid)
    end
    [screen.scrub, $?.exitstatus]
  end

  def test_new_asks_and_explains_mistakes
    Dir.mktmpdir do |folder|
      screen, status = type_into("new", "--no-install", chdir: folder,
        "name of your app": "my shop\r", "not a good name": "\u0015my-shp\e[Do\r", "want to build": "\e[B\r",
        "is it called": "Café 日本\r", "is it about": "\r", "Which database": "\r")
      assert_equal 0, status, screen
      assert_includes screen, "oba admin you@example.com"
      assert_path_exists "#{folder}/my-shop/api/login/post.rb"
      assert_includes File.read("#{folder}/my-shop/app.rb"), "Café 日本"

      screen, status = type_into("add", chdir: "#{folder}/my-shop", "want to add": "\e[B\r", "name of the model": "post\r")
      assert_equal 0, status, screen
      assert_path_exists "#{folder}/my-shop/models/post.rb"
    end
  end

  def test_every_method_of_an_api
    Dir.mktmpdir do |folder|
      assert oba("new", "shop", "--yes", "--api", "--no-install", chdir: folder).last
      app = "#{folder}/shop"
      screen, status = type_into("add", "api", "books/_id", chdir: app, "Which method": "\e[B\e[B\e[B\r")
      assert_equal 0, status, screen
      assert_path_exists "#{app}/api/books/_id/patch.rb"
      %w[get post put delete].each { |method| assert oba("add", "api", "books", "--method", method, chdir: app).last }
      assert_includes File.read("#{app}/api/books/post.rb"), "status 201"
      refute_includes File.read("#{app}/api/books/put.rb"), "status"
      assert_equal 4, Dir["#{app}/test/api_books_*_test.rb"].count { !it.include?("id") }
      refute oba("add", "page", "x", "--method", "post", chdir: app).last
    end
  end

  def test_escape_stops_without_changes
    Dir.mktmpdir do |folder|
      screen, status = type_into("new", "shop", chdir: folder, "want to build": "\e")
      assert_equal 130, status
      assert_includes screen, "Nothing else was changed"
      assert_empty Dir.children(folder)
    end
  end

  def test_a_forgotten_name_without_a_terminal
    out, ok = oba("new", "--yes", chdir: Dir.tmpdir)
    refute ok
    assert_includes out, "The app needs a name"
  end

  def test_mistakes_get_a_clear_answer
    Dir.mktmpdir do |folder|
      out, ok = oba("dev", chdir: folder)
      refute ok
      assert_includes out, "This folder is not an oba app"
      out, ok = oba("ruotes", chdir: folder)
      refute ok
      assert_includes out, "oba routes"
      refute_includes out, ".rb:", "no backtrace"
    end
  end
end
