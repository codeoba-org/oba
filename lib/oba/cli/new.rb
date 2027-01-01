require "erb"
require "open3"

module Oba
  module CLI
    # `oba new`: asks a few questions and writes the starter app.
    class New
      TEMPLATES = File.expand_path("../../../templates", __dir__)
      GEM_ROOT = File.expand_path("../../..", __dir__)
      LOGINS = [["Password", :password, "with a verified email"], ["Magic link", :magic_link, "a login link by email"], ["Google", :google, "needs keys from Google"], ["GitHub", :github, "needs keys from GitHub"]].freeze

      SERVICES = { google: "Google", github: "GitHub" }.freeze

      # Files that belong to one login method, or to several that share them.
      ONLY = {
        %i[password] => %w[web/signup web/password web/verify web/login/post.rb web/login/confirm/post.rb web/account/password jobs/send_verification jobs/send_reset mail/verify mail/reset_password],
        %i[magic_link] => %w[web/login/magic web/login/link jobs/send_login_link mail/login_link],
        SERVICES.keys => %w[web/login/_provider]
      }.freeze
      NEEDS_USERS = %w[web/login web/logout web/account web/notes models migrations/20260101000001 migrations/20260101000003
        test/notes_test test/login_test test/admin_test test/account_test jobs mail].freeze

      attr_reader :folder, :site_name, :description, :database, :logins

      def initialize(path, options)
        @given = path # may be nil. Then it asks.
        @options = options
      end

      def run
        problem = @given && problem_with(@given)
        raise SetupError.new(problem.first, hint: problem.last) if problem
        raise SetupError.new("The app needs a name", hint: "For example: oba new my-app") unless @given || UI.ask?
        UI.logo("Let's make a new app.")
        path = @given || UI.ask("What is the name of your app?", hint: "Its folder gets this name, such as my-app.") { problem_with(it)&.join(". ") }
        @path = File.expand_path(path)
        @folder = File.basename(@path)
        questions
        UI.info("Creating #{@site_name} in #{relative_path}")
        UI.step("Writing files") { write }
        finish if @options[:install]
        steps = ["cd #{relative_path}"]
        steps += ["bundle install", "npm install", "oba migrate"] unless @options[:install]
        steps += @first_steps.to_a
        steps << ["oba admin you@example.com", "opens the admin panel to you"] if @logins.any?
        steps << "oba dev"
        UI.info(@options[:install] && !@first_steps ? "#{@site_name} is ready. Start it with:" : "The files are ready. What is left to do:")
        UI.next_steps(*steps)
      end

      private

      # [what is wrong, what to do], or nil
      def problem_with(path)
        path = File.expand_path(path)
        return ["#{File.basename(path)} is not a good name", "Use letters, numbers, dashes and underscores, such as my-app."] unless File.basename(path).match?(/\A[a-zA-Z][\w\-]*\z/)
        ["The folder #{File.basename(path)} already has files in it", "Choose another name."] if Dir.exist?(path) && !Dir.empty?(path)
      end

      def questions
        raise SetupError.new("An app made with --api always logs in with a password", hint: "Leave out --login. You can change the files in api/ afterwards.") if @options[:api] && @options[:login]
        @api = @options.fetch(:api) { UI.choose("What do you want to build?", [["Website", false, "Svelte pages, with Ruby behind them"], ["API", true, "JSON for apps and other sites, no pages"]], default: false) }
        title = @folder.split(/[-_]/).map(&:capitalize).join(" ")
        @site_name = @options[:name] || UI.ask("What is it called?", default: title, hint: "People see this name. Enter takes the suggestion.")
        @description = @options[:description] || UI.ask("What is it about?", hint: "One sentence, for search engines and AI.", default: "#{@site_name} is a new #{api? ? "API" : "website"}")
        @database = @options[:database] || UI.choose("Which database?", [["SQLite", "sqlite", "one file, nothing to install"], ["Postgres", "postgres", "needs a Postgres server"]], default: "sqlite")
        return @logins = [:password] if api?
        @logins = @options[:login] ? parse_logins : UI.choose("How do people log in?", LOGINS, default: %i[password magic_link], many: true, hint: "Space marks, Enter continues. Nothing marked means no login.")
      end

      def api? = @api
      def services = SERVICES.slice(*@logins)

      def parse_logins
        return [] if @options[:login] == "none"
        list = @options[:login].split(",").map { it.strip.to_sym }
        unknown = list - LOGINS.map { it[1] }
        raise SetupError.new("Unknown login: #{unknown.join(", ")}", hint: "Use password, magic_link, google, github or none.") if unknown.any?
        list
      end

      def write
        files = files_in("shared").merge(files_in(api? ? "api" : "web"))
        files.each do |file, source|
          target = File.join(@path, target_name(file))
          FileUtils.mkdir_p(File.dirname(target))
          file.end_with?(".tt") ? File.write(target, ERB.new(File.read(source), trim_mode: "-").result(binding)) : FileUtils.cp(source, target)
        end
      end

      # { "web/page.rb" => its full path }
      def files_in(kind)
        folder = File.join(TEMPLATES, kind)
        Dir.glob("**/*", base: folder).select { File.file?(File.join(folder, it)) }.reject { skip?(it) }.to_h { [it, File.join(folder, it)] }
      end

      def skip?(file)
        return false if api?
        return true if @logins.empty? && NEEDS_USERS.any? { file.start_with?(it) } && file != "mail/layout.svelte"
        ONLY.any? { |methods, paths| !methods.intersect?(@logins) && paths.any? { file.start_with?(it) } }
      end

      def target_name(file)
        name = file.delete_suffix(".tt")
        { "gitignore" => ".gitignore", "dockerignore" => ".dockerignore", "rubocop.yml" => ".rubocop.yml", "env" => ".env", "env.example" => ".env.example" }.fetch(name, name)
      end

      def finish
        UI.step("Installing gems") { sh("bundle", "install") }
        UI.step("Installing npm packages") { sh("npm", "install", "--no-fund", "--no-audit") }
        oba = [RbConfig.ruby, File.join(GEM_ROOT, "exe/oba")]
        Frontend.copy_client(@path)
        ["", "_test"].each { sh("createdb", database_name + it, may_fail: true) } if @database == "postgres"
        if @database != "postgres" || system("psql", database_name, "-c", "", out: File::NULL, err: File::NULL)
          UI.step("Preparing the database") { sh(*oba, "migrate"); sh(*oba, "types") unless api? }
          return
        end
        UI.warn("Postgres can't be reached yet")
        @first_steps = ["start Postgres, or change DATABASE_URL in .env", "createdb #{database_name}; createdb #{database_name}_test", "oba migrate"]
      end

      def database_name = @folder.tr("-", "_")

      def sh(*command, may_fail: false)
        # `bundle exec oba new` must not make the new app look for its gems before they are installed.
        env = { "BUNDLE_GEMFILE" => nil, "BUNDLER_SETUP" => nil, "RUBYOPT" => nil, "OBA_ROOT" => nil }
        out, status = Open3.capture2e(env, *command, chdir: @path)
        puts out if UI.verbose
        return if status.success? || may_fail
        raise SetupError.new("`#{command.map { File.basename(it) }.join(" ")}` did not work", out.lines.last(15).join, hint: "The files are in #{@path}. Fix the problem, then run this command there.")
      rescue Errno::ENOENT
        raise SetupError.new("#{command.first} is not installed", hint: command.first == "npm" ? "Install Node 22 or later from https://nodejs.org" : nil) unless may_fail
      end

      # While oba is used from its source folder, the app points there.
      def oba_path = Gem.path.any? { GEM_ROOT.start_with?(it) } ? nil : GEM_ROOT
      def oba_gem = oba_path ? %(gem "oba", path: ENV.fetch("OBA_PATH", #{oba_path.inspect})) : %(gem "oba", "~> #{Oba::VERSION}")
      def relative_path = @path.delete_prefix("#{Dir.pwd}/")
    end
  end
end
