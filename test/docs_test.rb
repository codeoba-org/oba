require_relative "helper"
require "tmpdir"
require "open3"

# Every example in docs/ whose first line names a file goes into a new app, which is then checked and tested.
# Slow, because it installs packages: DOCS_TEST=1 bundle exec rake
class DocsTest < Minitest::Test
  DOCS = File.expand_path("../docs", __dir__)
  EXE = File.expand_path("../exe/oba", __dir__)

  OPEN_EVERYTHING = <<~'RUBY'
    require_relative "test_helper"

    class ExamplesTest < Oba::Test
      def test_every_page_opens
        Post.create!(slug: "hello", title: "Hello post", text: "Text", published_at: Time.now)
        assert_includes visit("/posts/hello"), "<h1>Hello post</h1>"
        assert_includes visit("/sitemap.xml"), "/posts/hello"
        login create_user
        %w[/bookmarks /settings /feedback /search?text=a /feed /rooms/1 /ask /pricing].each do |path|
          visit path
          assert_status 200
        end
      end

      def test_maintenance
        FileUtils.touch("tmp/maintenance")
        assert_equal "Moving", visit("/")
        assert_status 503
      ensure
        FileUtils.rm_f("tmp/maintenance")
      end

      def test_settings
        user = login create_user(password: "an old password")
        File.binwrite("tmp-photo.png", "\x89PNG\r\n\x1a\n".b + "0" * 50)
        post "/settings/profile", { name: "Ada", photo: upload("tmp-photo.png", "image/png") }
        assert_redirect "/settings"
        assert Oba.storage.exists?(user.reload.photo)
        post "/settings/profile", { name: "Ada", photo: upload("Gemfile", "image/png") }
        assert_invalid :photo
        post "/settings/password", { password: "a new password" }
        assert_redirect "/settings"
        assert Oba::Auth.check(user.email, "a new password")
        delete "/account"
        assert_redirect "/"
        assert_nil User.find_by(id: user.id)
      end

      def test_api_and_downloads
        user = login create_user
        use_api_token user
        post "/api/notes", { text: "Buy milk" }
        assert_status 201
        get "/api/notes"
        assert_equal ["Buy milk"], json[:notes].map { it[:text] }
        assert_equal "Buy milk", visit("/notes/export")
        assert_equal({ count: 1 }, CountNotes.new(user).run(Struct.new(:word).new("milk")))
      end

      def test_the_welcome_email
        SendWelcome.later(create_user.id)
        run_jobs
        mail = emails.last
        assert_includes mail.html, "Write your first note</a>"
        assert_match(/<style[^>]*>.*font-weight: ?600/m, mail.html, "styles are inside the email")
        assert_includes mail.html, "Docs</p>", "the layout is around it"
        refute_includes mail.html, "<!--"
        assert_includes mail.text, "Write your first note: #{Oba.site.url}/notes"
      end

      def test_an_email_with_a_forgotten_prop_is_not_sent
        error = assert_raises(RuntimeError) { Oba.send_mail("welcome", to: "a@example.com", subject: "x", email: "a") }
        assert_match "send_mail got no", error.message
        assert_empty emails
      end
    end
  RUBY

  def test_links_between_the_docs_work
    [*Dir["#{DOCS}/*.md"], File.expand_path("../README.md", DOCS)].each do |file|
      File.read(file).scan(/\]\((?!https?:)([^)#]*)(?:#([^)]+))?\)/) do |path, anchor|
        target = path.empty? ? file : File.expand_path(path, File.dirname(file))
        assert File.exist?(target), "#{File.basename(file)} links to #{path}"
        next unless anchor
        titles = File.read(target).scan(/^#+ (.+)$/).flatten.map { it.downcase.gsub(/[^\w\- ]/, "").tr(" ", "-") }
        assert_includes titles, anchor, "#{File.basename(file)} links to #{path}##{anchor}"
      end
    end
  end

  # An agent trusts these names, so a renamed page must not leave a wrong one behind.
  def test_the_skills_name_docs_that_exist
    Dir[File.expand_path("../skills/*/SKILL.md", __dir__)].each do |skill|
      File.read(skill).scan(/([a-z][a-z-]*\.md)\b/).flatten.each { |name| assert_path_exists "#{DOCS}/#{name}", "#{skill} names #{name}" }
    end
  end

  def test_the_examples_work
    skip "DOCS_TEST is not set" unless ENV["DOCS_TEST"]
    Dir.mktmpdir do |folder|
      run!(folder, "new", "docs", "--yes", "--login", "password,magic_link,google,github")
      app = File.join(folder, "docs")
      %w[stripe ai mcp].each { run!(app, "add", it) }
      run!(app, "add", "model", "bookmark") # the first step of start.md, which then shows its migration
      FileUtils.rm(Dir["#{app}/migrations/*_create_bookmarks.rb"])
      gems = "gem \"stripe\"\ngem \"anthropic\"\ngem \"mcp\"\ngem \"websocket-driver\"\n"
      File.write("#{app}/Gemfile", gems, mode: "a")
      system({ "BUNDLE_GEMFILE" => nil, "BUNDLER_SETUP" => nil, "RUBYOPT" => nil }, "bundle", "install", chdir: app, out: File::NULL) || flunk("bundle install")
      settings = File.read("#{app}/app.rb").sub("Oba.app do", "require_relative \"lib/maintenance\"\n\nOba.app do\n  payments :stripe, plans: { pro: \"price_1\" }")
        .sub(/^ *use Oba::Middleware::RequestID\n/) { "#{it}    use Maintenance, message: \"Moving\"\n" }
      File.write("#{app}/app.rb", settings)
      examples = Dir["#{DOCS}/*.md"].sort.flat_map { File.read(it).scan(/^```\w+\n(?:#|<!--|<%#) ((?:web|api|models|jobs|mail|ai|lib|migrations|test)\/\S+)[^\n]*\n(.*?)^```/m) }
      assert_operator examples.size, :>, 30
      examples.each_with_index do |(path, code), i|
        file = File.join(app, path.sub("...", (20260601000000 + i).to_s))
        FileUtils.mkdir_p(File.dirname(file))
        File.write(file, code)
      end
      File.write("#{app}/test/examples_test.rb", OPEN_EVERYTHING)
      run!(app, "migrate")
      run!(app, "types")
      puts run!(app, "check")
      puts run!(app, "test", "--ssr")
    end
  end

  private

  def run!(folder, *args)
    env = { "OBA_ENV" => nil, "DATABASE_URL" => nil, "REDIS_URL" => nil, "BUNDLE_GEMFILE" => nil, "BUNDLER_SETUP" => nil, "RUBYOPT" => nil, "OBA_ROOT" => nil }
    out, status = Open3.capture2e(env, RbConfig.ruby, EXE, *args, chdir: folder)
    assert status.success?, "oba #{args.join(" ")}\n#{out}"
    out
  end
end
