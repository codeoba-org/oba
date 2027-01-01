require "thor"

module Oba
  module CLI
    class Main < Thor
      GROUPS = {
        "Start" => %w[new dev],
        "Build" => %w[add routes migrate console types],
        "Check" => %w[test check],
        "Go online" => %w[build start backup admin]
      }.freeze

      class_option :verbose, type: :boolean, desc: "Show every detail"

      def self.exit_on_failure? = true

      # Runs a command and turns every known problem into a readable message.
      def self.run(args)
        UI.verbose = args.include?("--verbose")
        UI.assume_yes = args.include?("--yes") || args.include?("-y")
        return help_screen if args.empty? || %w[help -h --help].include?(args.first) && args.size < 2
        return puts("oba #{Oba::VERSION}") if %w[-v --version version].include?(args.first)
        start(args, debug: true)
      rescue UI::Cancelled, Interrupt
        UI.gap
        UI.warn("Stopped. Nothing else was changed.")
        exit 130
      rescue Thor::UndefinedCommandError
        guess = DidYouMean::SpellChecker.new(dictionary: all_commands.keys).correct(args.first).first
        UI.error("There is no command called #{args.first}", nil, hint: guess ? "Did you mean: oba #{guess}" : "See all commands with: oba help")
        exit 1
      rescue Thor::Error => e
        UI.error("This command can't run like that", e.message.lines.first(3).join, hint: "See: oba help #{args.first}")
        exit 1
      rescue SetupError => e
        UI.error(e.title, e.details, hint: e.hint)
        exit 1
      rescue StandardError, SyntaxError, LoadError => e
        raise if UI.verbose
        frame = Oba.app ? Log.app_frames(e).first : nil
        UI.error(e.message.lines.first(8).join.chomp, frame ? "#{frame[:file]}:#{frame[:line]}" : "#{e.class} in #{Array(e.backtrace).first}", hint: "Add --verbose to see everything.")
        exit 1
      end

      def self.help_screen
        UI.logo("A full stack framework for Ruby and Svelte. Version #{Oba::VERSION}")
        GROUPS.each do |group, names|
          puts "  #{UI.paint(group, :yellow)}"
          names.each { |name| puts "    #{UI.paint(name.ljust(10), :green)} #{all_commands[name].description}" }
          puts
        end
        puts "  #{UI.paint("More about one:", :soft)} oba help new\n\n"
      end

      # `oba help new`. Thor calls this.
      def self.command_help(_shell, name)
        command = all_commands[name.to_s] or raise Thor::UndefinedCommandError.new(name, all_commands.keys, nil)
        puts "\n  #{UI.paint("Does", :yellow)}\n    #{command.description}\n\n  #{UI.paint("Usage", :yellow)}\n    oba #{command.usage}\n\n"
        options = command.options.values + class_options.values
        rows = options.map { |option| [[*option.aliases, option.default == true ? "--no-#{option.name}" : option.switch_name].join(", ") + option_values(option), option.description.to_s] }
        widest = rows.map { it[0].length }.max
        puts "  #{UI.paint("Options", :yellow)}"
        rows.each { |switch, about| puts "    #{UI.paint(switch.ljust(widest), :green)}  #{about}".rstrip }
        puts
      end

      def self.option_values(option)
        return "" if option.type == :boolean
        "=#{option.enum ? option.enum.join("|") : option.name.upcase}"
      end

      desc "new [NAME]", "Create an app"
      option :name, desc: "The site's name"
      option :description, desc: "One sentence about the site"
      option :database, enum: %w[sqlite postgres], desc: "Where the data is"
      option :api, type: :boolean, desc: "Only an API and an admin panel, without pages"
      option :login, desc: "password,magic_link,google,github or none"
      option :yes, type: :boolean, aliases: "-y", desc: "Use the defaults without asking"
      option :install, type: :boolean, default: true, desc: "Only write the files, without gems and npm packages"
      def new(folder = nil) = New.new(folder, options).run

      desc "dev", "Run the app on this computer, with live reload"
      option :port, type: :numeric, default: 3000
      def dev
        needs_app_folder
        Dev.new(root, port: options[:port]).run
      end

      desc "routes", "List every URL, its file and who can open it"
      option :json, type: :boolean
      def routes
        app = load_app.boot
        rows = app.router.routes.sort_by { [it.pattern, it.method] }.map { [it.method, it.pattern, it.file, Access.describe(it.access)] }
        rows += app.mounts.map { |path, _| ["ANY", "#{path}/*", "app.rb", "mounted"] }
        return puts(::JSON.pretty_generate(rows.map { %i[method url file access].zip(it).to_h })) if options[:json]
        colors = { "GET" => :blue, "DELETE" => :red, "ANY" => :soft }
        UI.gap
        rows.each { |method, url, file, access| UI.row("#{UI.paint(method.ljust(6), colors.fetch(method, :yellow))} #{url}", "#{UI.paint(file, :soft)} › #{access}") }
        UI.paragraph("  #{UI.paint("#{rows.size} routes", :soft)}")
      end

      desc "check", "Find mistakes without opening the app"
      option :json, type: :boolean
      option :launch, type: :boolean, desc: "Also list what is left to do before going online"
      def check
        check = Check.new(load_app)
        problems = []
        UI.info("Looking for mistakes") unless options[:json]
        check.run do |name, found|
          problems.concat(found)
          next if options[:json]
          found.empty? ? UI.row(name, "OK", :green) : UI.row(name, "FAIL", :red)
          found.each { show(it) }
        end
        launch = options[:launch] ? check.launch : []
        if options[:json]
          puts ::JSON.pretty_generate({ problems: problems.map(&:to_h), launch: launch.map(&:to_h) })
        elsif options[:launch]
          UI.info(launch.empty? ? "Everything is ready to go online" : "Before going online")
          launch.each { |p| UI.line("#{UI.paint("➜", :accent)} #{[p.title, p.where].compact.join("  ")}#{"\n    #{UI.paint(p.hint, :soft)}" if p.hint}") }
        end
        UI.gap unless options[:json]
        exit 1 if problems.any? || launch.any?
      end

      desc "test [FILES]", "Run the tests"
      option :ssr, type: :boolean, desc: "Also render every page with Node, like in production"
      def test(*files)
        needs_app_folder
        files = Dir[File.join(root, "test/**/*_test.rb")].sort if files.empty?
        raise SetupError.new("There are no tests", hint: "Tests live in test/ and end with _test.rb") if files.empty?
        env = { "OBA_ENV" => "test" }
        if options[:ssr]
          Frontend.build(root)
          port = Processes.free_port(13800)
          node = Process.spawn({ "OBA_SSR_PORT" => port.to_s }, "node", File.join(root, "ssr/server.js"))
          Dev.wait_for(port)
          env["OBA_SSR_URL"] = "http://127.0.0.1:#{port}"
        end
        loader = "ARGV.each { |file| require File.expand_path(file) }; ARGV.clear"
        passed = system(env, RbConfig.ruby, "-I#{File.join(root, "test")}", "-e", loader, *files)
        exit 1 unless passed
      ensure
        Process.kill("TERM", node) if node
      end

      desc "types", "Write web/oba.gen.ts again"
      def types
        app = load_app.boot
        Types.write(app)
        UI.info(app.website? ? "Wrote web/oba.gen.ts" : "This app has no pages, so it needs no types")
      end

      desc "add [KIND] [NAME]", "Create files: page, api, model, migration, job, mail, stripe, polar, ai, mcp or skills"
      option :method, enum: %w[get post put patch delete], desc: "For an api. Without it, oba asks"
      option :yes, type: :boolean, aliases: "-y", desc: "Use GET without asking"
      def add(kind = nil, name = nil)
        raise Thor::Error, "--method only fits: oba add api" if options[:method] && ![nil, "api"].include?(kind)
        Add.new(needs_app_folder, kind, name, method: options[:method]).run
      end

      desc "migrate [new NAME|status|undo]", "Change the database"
      option :json, type: :boolean
      option :yes, type: :boolean, aliases: "-y"
      def migrate(action = nil, name = nil)
        return Add.new(needs_app_folder, "migration", name || raise(Thor::Error, "Give it a name: oba migrate new create_posts")).run if action == "new"
        app = load_app
        raise SetupError.new("This app has no database", hint: "Set DATABASE_URL.") unless app.db?
        app.connect
        case action
        when nil
          waiting = Database.pending
          return UI.info("The database is up to date") if waiting.empty?
          UI.info("Running #{waiting.size} #{waiting.size == 1 ? "migration" : "migrations"}")
          Database.migrate { |file, work| UI.step(file, &work) }
          UI.gap
        when "status"
          done = Database.applied
          rows = Database.files.map { [it, done.include?(it) ? "done" : "waiting"] }
          return puts(::JSON.generate(rows.map { { file: it[0], status: it[1] } })) if options[:json]
          UI.gap
          rows.each { |file, status| UI.row(file, status.upcase, status == "done" ? :green : :yellow) }
          UI.gap
        when "undo"
          last = Database.applied.last or raise SetupError.new("There is no migration to undo")
          UI.confirm!("This undoes #{last} in #{Oba.env}. Its data will be lost.", File.basename(root)) if Oba.production? || UI.ask?
          UI.step("Undoing #{last}") { Database.undo }
        else raise Thor::Error, "Unknown: #{action}. Use new, status or undo."
        end
      end

      desc "console", "Open Ruby with the app loaded"
      def console
        app = load_app.boot
        app.load_everything
        require "irb"
        ARGV.clear
        UI.title("#{Oba.site.name} (#{Oba.env})")
        IRB.start
      end

      desc "build", "Build the frontend for production"
      def build
        ENV["OBA_BUILD"] = "1"
        app = load_app(env: "production")
        return UI.info("This app has no Svelte, so there is nothing to build") unless app.svelte?
        # The types stay as they are, because they come from the database and a build has none.
        raise SetupError.new("web/oba.gen.ts is missing", hint: "Run: oba types, and commit the file.") if app.website? && !File.exist?(File.join(root, "web/oba.gen.ts"))
        Frontend.build(root, ssr: app.ssr? || app.mails?)
      end

      desc "start [web|jobs]", "Run the app for production"
      option :port, type: :numeric, default: ENV.fetch("PORT", 3000).to_i
      option :host, default: "0.0.0.0"
      option :migrate, type: :boolean, desc: "Run waiting migrations first"
      def start(only = nil)
        raise Thor::Error, "Use web, jobs or nothing" unless [nil, "web", "jobs"].include?(only)
        app = load_app(env: "production")
        if app.db?
          app.connect
          Database.migrate if options[:migrate]
          raise SetupError.new("Some migrations have not run", Database.pending.join("\n"), hint: "Run: oba migrate, or start with --migrate") if Database.pending.any?
        end
        raise SetupError.new("The frontend is not built", hint: "Run: oba build") if app.website? && only != "jobs" && !File.exist?(File.join(root, "public/build/.vite/manifest.json"))
        raise SetupError.new("The emails are not built", hint: "Run: oba build") if app.mails? && !File.exist?(File.join(root, "ssr/server.js"))
        app.boot
        Database.disconnect if app.db?
        programs = Processes.new
        this = [RbConfig.ruby, File.expand_path("../../../exe/oba", __dir__)]
        env = { "OBA_ENV" => Oba.env }
        # Node draws pages and emails.
        if app.svelte? && (app.mails? || (app.ssr? && only != "jobs"))
          raise SetupError.new("Node is not installed", hint: "Install Node 22 or later. It draws the pages and emails.") unless system("node", "--version", out: File::NULL, err: File::NULL)
          port = Processes.free_port(13714)
          programs.add("ssr", { "OBA_SSR_PORT" => port.to_s, "NODE_ENV" => "production" }, "node", File.join(root, "ssr/server.js"))
          env["OBA_SSR_URL"] = "http://127.0.0.1:#{port}"
        end
        unless only == "jobs"
          programs.add("web", env, *this, "web", "--port", options[:port].to_s, "--host", options[:host])
        end
        programs.add("jobs", env, *this, "jobs") if only != "web" && app.db?
        Oba.log.info("starting", url: Oba.site.url, port: options[:port])
        programs.run
      end

      desc "web", "Run only the web server", hide: true
      option :port, type: :numeric, default: 3000
      option :host, default: "0.0.0.0"
      def web
        app = load_app.boot
        app.load_everything
        require "puma"
        require "puma/configuration"
        require "puma/launcher"
        threads = ENV.fetch("OBA_THREADS", 5).to_i
        workers = ENV.fetch("OBA_WORKERS", 0).to_i
        config = Puma::Configuration.new do |c|
          c.bind "tcp://#{options[:host]}:#{options[:port]}"
          c.threads threads, threads
          c.workers workers
          c.environment "production"
          c.app app
          c.quiet
          c.force_shutdown_after 25
          if workers > 0
            c.preload_app!
            c.before_fork { Database.disconnect if app.db? }
          end
        end
        Puma::Launcher.new(config, log_writer: Puma::LogWriter.new(File.open(File::NULL, "w"), $stderr)).run
      end

      desc "jobs", "Run only the jobs", hide: true
      def jobs
        app = load_app.boot
        app.load_everything
        worker = Jobs.new
        %w[TERM INT].each { |signal| trap(signal) { worker.stop } }
        worker.start
      end

      desc "backup [list|restore NAME TARGET]", "Copy the database, list the copies or restore one"
      option :yes, type: :boolean, aliases: "-y"
      def backup(action = nil, name = nil, target = nil)
        load_app.connect
        case action
        when nil then UI.info("Saved #{UI.step("Copying and checking the database") { Backup.make }}")
        when "list"
          copies = Backup.list
          copies.empty? ? UI.line("There are no backups yet.") : copies.each { UI.line(it) }
        when "restore"
          raise Thor::Error, "Use: oba backup restore NAME TARGET\nTARGET is a new file or a new Postgres database name" unless name && target
          UI.step("Restoring #{name}") { Backup.restore(name, target) }
          UI.next_steps("Look at the new database, then point DATABASE_URL at it.")
        else raise Thor::Error, "Unknown: #{action}. Use list or restore."
        end
      end

      desc "admin [EMAIL]", "Make someone an admin"
      option :yes, type: :boolean, aliases: "-y", desc: "Create the user without asking"
      def admin(email = nil)
        app = load_app.boot
        raise SetupError.new("This app has no users") unless app.user_model?
        email ||= UI.ask("Who should be an admin?", hint: "Their email address") { "That is not an email address." unless Auth.normalize(it).match?(EMAIL) }
        raise SetupError.new("Which user?", hint: "For example: oba admin you@example.com") unless email
        email = Auth.normalize(email)
        raise SetupError.new("#{email} is not an email address") unless email.match?(EMAIL)
        user = ::User.find_by(email:)
        # A typing mistake would give a stranger an admin account, so a new user is never made silently.
        if user.nil? && !options[:yes] && !(UI.ask? && UI.yes?("There is no user with the email #{email}. Create one?", default: false))
          raise SetupError.new("There is no user with the email #{email}", hint: "Sign up in the app first, or run: oba admin #{email} --yes")
        end
        user ||= ::User.new(email:, verified_at: Time.now)
        password = SecureRandom.alphanumeric(20) if user.password_hash.nil? && app.logins.include?(:password)
        user.password_hash = Auth.hash_password(password) if password
        user.update!(role: "admin")
        UI.info("#{user.email} is an admin now")
        UI.warn("This email isn't verified. Make sure that this account is really theirs.") unless user.verified_at
        UI.line("Password: #{password}   (shown only once)") if password
        UI.next_steps("log in at #{Oba.url(app.admin_path)}") if app.admin_path
      end

      no_commands do
        def show(problem)
          texts = [problem.title, problem.hint].map { |text| text.to_s.lines.flat_map { UI.wrap(it, UI.columns - 8) } }
          where = UI.paint(problem.where, :soft) if problem.where
          UI.paragraph(UI.indent([*texts[0], *where, *texts[1]].join("\n"), 4))
        end

        def root = ENV["OBA_ROOT"]

        def needs_app_folder
          root || raise(SetupError.new("This folder is not an oba app", hint: "Go to your app's folder, or create one with: oba new myapp"))
        end

        def load_app(env: nil)
          needs_app_folder
          ENV["OBA_ENV"] ||= env if env
          Dir.chdir(root)
          require File.join(root, "app.rb")
          Oba.app!
        end
      end
    end
  end
end
