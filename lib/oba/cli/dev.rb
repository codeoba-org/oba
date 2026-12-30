require "io/console"
require "socket"
require "puma"
require "puma/server"

module Oba
  module CLI
    # `oba dev`: Ruby and the jobs run in this process, so `binding.irb` gets the keyboard. Vite runs beside it.
    class Dev
      def self.wait_for(port, seconds: 20)
        deadline = Time.now + seconds
        begin
          TCPSocket.new("127.0.0.1", port).close
        rescue SystemCallError
          raise SetupError.new("A program did not start in #{seconds} seconds", "port #{port}") if Time.now > deadline
          sleep 0.05
          retry
        end
      end

      def initialize(root, port:)
        @root = root
        @wanted = port
        @events = Queue.new
      end

      def run
        Dir.chdir(@root)
        @website = Frontend.website?(@root)
        @svelte = @website || Dir["mail/**/*.svelte"].any?
        install_packages if @svelte
        choose_ports
        start_vite if @svelte
        load_app
        start_server
        start_jobs if Oba.app!.db?
        welcome
        watch_keys
        watch_files
        %w[INT TERM].each { |signal| trap(signal) { @events << :quit } }
        loop { break unless handle(@events.pop) }
      ensure
        stop_vite
      end

      private

      def install_packages
        return if Frontend.installed?(@root)
        title, details, hint = Frontend.missing(@root)
        raise SetupError.new(title, details, hint:) unless File.exist?(File.join(@root, "package.json")) && UI.yes?("The npm packages are not installed. Install them now?")
        UI.step("Installing npm packages") { system("npm", "install", "--no-fund", "--no-audit", out: File::NULL) or raise SetupError.new("npm install did not work", hint: "Run it yourself to see why.") }
      end

      def choose_ports
        @port = Processes.free_port(@wanted)
        UI.warn("Port #{@wanted} is taken, so this uses #{@port}") if @port != @wanted
        ENV["SITE_URL"] = "http://localhost:#{@port}"
        return unless @svelte
        @vite_port = Processes.free_port(5173)
        ENV["OBA_VITE_PORT"] = @vite_port.to_s
        ENV["OBA_VITE_URL"] = "http://127.0.0.1:#{@vite_port}"
      end

      def start_vite
        Frontend.copy_client(@root)
        reader, writer = IO.pipe
        @vite = Process.spawn(File.join(@root, "node_modules/.bin/vite"), "--clearScreen", "false", out: writer, err: writer, in: File::NULL, pgroup: true)
        writer.close
        # Vite repeats what the browser shows. Only its errors are interesting here.
        Thread.new { reader.each_line { |line| puts "  #{line}" if UI.verbose || line.match?(/error/i) } }
        self.class.wait_for(@vite_port)
      end

      def stop_vite
        Process.kill("TERM", -@vite) if @vite
      rescue Errno::ESRCH
        nil
      end

      # If the app can't start, shows why and tries again after the next change.
      def load_app
        require File.join(@root, "app.rb")
        run_migrations
        Oba.app!.boot
      rescue SetupError, StandardError, SyntaxError, LoadError => e
        if e.is_a?(SetupError) then UI.error(e.title, e.details, hint: e.hint)
        else UI.error(e.message.lines.first(6).join.chomp, Array(e.backtrace).find { it.start_with?(@root) }&.delete_prefix("#{@root}/"))
        end
        UI.line(UI.paint("Waiting for a change...", :soft))
        before = stamp
        sleep 0.3 while stamp == before
        restart
      end

      def run_migrations
        app = Oba.app!
        return unless app.db?
        app.connect
        waiting = Database.pending
        return if waiting.empty?
        UI.warn("#{waiting.size} #{waiting.size == 1 ? "migration has" : "migrations have"} not run", waiting.join(", "))
        Database.migrate { |file, work| UI.step(file, &work) } if UI.yes?("Run #{waiting.size == 1 ? "it" : "them"} now?")
      end

      def start_server
        writer = Puma::LogWriter.new(File.open(File::NULL, "w"), $stderr)
        @server = Puma::Server.new(Oba.app!, nil, { min_threads: 1, max_threads: 5, log_writer: writer, environment: "development", force_shutdown_after: 1 })
        @server.add_tcp_listener("127.0.0.1", @port)
        begin
          @server.add_tcp_listener("::1", @port) # browsers may open localhost over IPv6
        rescue SystemCallError
          nil
        end
        @server.run
      end

      def start_jobs
        worker = Jobs.new(threads: 0)
        Thread.new do
          loop do
            ran = Oba.app!.with_current_code do
              worker.run_schedules
              worker.run_one
            end
            sleep 0.5 unless ran
          rescue => e
            Oba.log.error("jobs stopped", error: e.message.lines.first&.chomp)
            sleep 3
          end
        end
      end

      def welcome
        UI.info("#{Oba.site.name} is running")
        admin = Oba.app!.admin_path
        rows = [[@website ? "App" : "API", start_page], *([["Admin", admin]] if admin), ["Debug", "/_oba"], ["Mail", "/_oba/mail"]]
        rows.each { |name, path| puts "  #{UI.paint("➜", :accent)} #{name.ljust(7)} #{UI.paint("http://localhost:#{@port}#{path}", :accent)}" }
        puts
        puts "  #{%w[o:open r:restart t:test c:check q:quit].map { |pair| k, v = pair.split(":"); "#{UI.paint(k, :bold)} #{UI.paint(v, :soft)}" }.join("   ")}\n\n" if $stdin.tty?
      end

      def start_page = @website ? "" : "/api"

      def watch_keys
        return unless $stdin.tty?
        Thread.new do
          loop do
            next unless $stdin.wait_readable(0.2)
            next sleep(0.3) if paused_at_breakpoint?
            key = $stdin.raw(min: 0, time: 1) { it.getc }
            @events << { "o" => :open, "r" => :restart, "t" => :test, "c" => :check, "q" => :quit, "\u0003" => :quit }[key]
          end
        end
      end

      def paused_at_breakpoint? = Thread.list.any? { |thread| thread.backtrace.to_a.any? { it.include?("/irb/") || it.include?("/lib/debug/") } }

      def watch_files
        before = stamp(boot_only: true)
        Thread.new do
          loop do
            sleep 0.7
            @events << :restart if stamp(boot_only: true) != before
          end
        end
      end

      def stamp(boot_only: false)
        files = %w[app.rb .env Gemfile.lock].map { File.join(@root, it) }
        files += Dir[File.join(@root, "{web,api,models,jobs,ai,migrations}/**/*.rb")] unless boot_only
        files.select { File.exist?(it) }.map { [it, File.mtime(it).to_f] }
      end

      def handle(event)
        case event
        when :quit then puts; return false
        when :restart then UI.line(UI.paint("Restarting...", :soft)); restart
        when :open then system(RUBY_PLATFORM.include?("darwin") ? "open" : "xdg-open", "http://localhost:#{@port}#{@website ? "" : "/_oba/api"}", out: File::NULL, err: File::NULL)
        when :test, :check then system({ "OBA_VITE_URL" => nil, "OBA_ENV" => nil, "SITE_URL" => nil }, RbConfig.ruby, exe, event.to_s)
        end
        true
      end

      def exe = File.expand_path("../../../exe/oba", __dir__)

      def restart
        @server&.stop(true)
        stop_vite
        Process.wait(@vite) if @vite
        exec({ "SITE_URL" => nil }, RbConfig.ruby, exe, "dev", "--port", @wanted.to_s, *("--verbose" if UI.verbose))
      end
    end
  end
end
