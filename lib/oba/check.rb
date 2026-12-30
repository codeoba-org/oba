require "prism"
require "open3"

module Oba
  # `oba check` finds mistakes without opening the app. Every problem says where it is and what to do.
  class Check
    Problem = Struct.new(:title, :where, :hint) do
      def to_h = { title:, where:, hint: }.compact
    end

    # Methods whose first text becomes part of an SQL query. In the second list, every text does.
    SQL_THEN_VALUES = %i[sql find_by_sql count_by_sql execute exec_query select_all select_value select_values select_rows
      where not having find_by exists? update_all delete_by destroy_by].freeze
    ONLY_SQL = %i[order reorder group select from joins pluck pick].freeze

    def initialize(app) = @app = app

    # [name, problems] for each step, yielded as it finishes.
    def run
      steps = {
        "Ruby files and routes" => -> { load_app },
        "RuboCop" => -> { rubocop },
        "Database" => -> { migrations },
        "SQL" => -> { interpolated_sql },
        "TypeScript types" => -> { types },
        "Svelte" => -> { svelte }
      }
      steps.delete("TypeScript types") unless @app.website?
      steps.delete("Svelte") unless @app.svelte?
      steps.delete("RuboCop") unless rubocop?
      steps.each { |name, step| yield name, step.call }
    end

    # Only in apps that have the gem and its settings.
    def rubocop? = !Oba.production? && File.exist?(@app.path(".rubocop.yml")) && Gem.loaded_specs.key?("rubocop")

    def rubocop
      out, err, status = Open3.capture3(RbConfig.ruby, Gem.bin_path("rubocop", "rubocop"), "--format", "json", chdir: @app.root)
      return [] if status.success?
      problems = ::JSON.parse(out)["files"].flat_map do |file|
        file["offenses"].map { Problem.new(it["message"], "#{file["path"]}:#{it.dig("location", "start_line")}") }
      end
      problems.empty? ? [Problem.new("RuboCop failed", err.lines.first(3).join)] : problems
    rescue ::JSON::ParserError
      [Problem.new("RuboCop failed", (err + out).lines.first(3).join)]
    end

    def load_app
      @app.boot
      @app.load_everything
      []
    rescue SetupError => e
      [Problem.new(e.title, e.details, e.hint)]
    rescue ActiveRecord::StatementInvalid => e
      [Problem.new("A model can't read its table", e.message.lines.first.chomp, "Run: oba migrate")]
    rescue StandardError, SyntaxError, LoadError => e
      place = Log.app_frames(e).first
      [Problem.new(e.message.lines.first(6).join.chomp, place && "#{place[:file]}:#{place[:line]}")]
    end

    def migrations
      return [] unless @app.db? && Database.pending.any?
      [Problem.new("Some migrations have not run", Database.pending.join("\n"), "Run: oba migrate")]
    end

    # Finds where("name = '#{name}'") and similar, where user input could become part of the query.
    def interpolated_sql
      Dir[@app.path("{web,api,models,jobs,ai}/**/*.rb"), @app.path("app.rb")].flat_map do |file|
        Check.sql_in(File.read(file)).map do |line|
          Problem.new("SQL is built from a string with values inside", "#{file.delete_prefix("#{@app.root}/")}:#{line}",
            "Pass values separately: where(\"name = ?\", name)")
        end
      end
    end

    def types
      return [] unless @app.router
      return [] if Types.current?(@app)
      [Problem.new("web/oba.gen.ts is not up to date", nil, "Run: oba types")]
    rescue StandardError, SyntaxError
      [] # already reported by the first step
    end

    def svelte
      return [] if Oba.production? # the server has only the finished files
      program = @app.path("node_modules/.bin/svelte-check")
      return [Problem.new(*CLI::Frontend.missing(@app.root))] unless File.exist?(program)
      CLI::Frontend.copy_client(@app.root)
      out, status = Open3.capture2e(program, "--output", "machine", "--threshold", "error", chdir: @app.root)
      return [] if status.success?
      problems = out.scan(/^\d+ ERROR "([^"]+)" (\d+):\d+ "(.*)"$/).map { |file, line, text| Problem.new(text.gsub('\n', "\n").gsub('\"', '"').lines.first.chomp, "#{file}:#{line}") }
      problems.empty? ? [Problem.new("svelte-check failed", out.lines.last(10).join)] : problems
    end

    # What a website needs, and an API doesn't.
    def launch_website
      list = []
      template = File.expand_path("../../templates/web/public", __dir__)
      %w[favicon.ico icon.svg apple-touch-icon.png og.png].each do |name|
        file = @app.path("public", name)
        if !File.exist?(file) then list << Problem.new("public/#{name} is missing")
        elsif File.exist?(File.join(template, name)) && FileUtils.identical?(file, File.join(template, name))
          list << Problem.new("public/#{name} is still the placeholder", nil, "Replace it with your own.")
        end
      end
      llms = @app.path("public/llms.txt")
      list << Problem.new("public/llms.txt is not edited yet", nil, "Describe your site, and remove the line with TODO.") if File.exist?(llms) && File.read(llms).include?("TODO")
      list << Problem.new("Search engines are blocked", "app.rb", "Add `search_engines true` when you want to be found.") unless @app.instance_variable_get(:@search_engines)
      if @app.router
        SEO.public_pages(@app.router).each do |route|
          svelte = route.file.sub(/page\.\w+\z/, "page.svelte")
          next if File.read(@app.path(svelte)).match?(/<Seo[^>]*\btitle\b/m)
          list << Problem.new("A public page has no title", svelte, '<Seo title="..." description="..." />')
        end
      end
      list
    end

    # What is left to do before going online.
    def launch
      list = @app.website? ? launch_website : []
      list << Problem.new("The site has no description", "app.rb", 'Set it with: describe description: "..."') if @app.site.description.to_s.strip.empty?
      if Oba.production?
        list << Problem.new("SITE_URL still points to localhost", nil, "Set it to the public address, such as https://example.com") if @app.site.url.include?("localhost")
        list << Problem.new("Email can't be sent", nil, "Set SMTP_URL.") if @app.logins.any? && @app.settings.smtp_url.nil?
        list << Problem.new("There are no backups", nil, "Set BACKUP_URL and add `schedule \"every day at 03:00\", Oba::Backup::Daily` to app.rb.") if @app.db? && @app.settings.backup_url.nil?
      end
      list
    end

    class << self
      # The lines of a Ruby text where values are put into SQL.
      def sql_in(ruby)
        lines = []
        walk(Prism.parse(ruby).value) do |call|
          texts = call.arguments&.arguments.to_a
          texts = texts.first(1) if SQL_THEN_VALUES.include?(call.name)
          lines << call.location.start_line if (SQL_THEN_VALUES + ONLY_SQL).include?(call.name) && texts.any? { built_text?(it) }
        end
        lines
      end

      private

      def walk(node, &block)
        return unless node
        block.call(node) if node.is_a?(Prism::CallNode)
        node.compact_child_nodes.each { walk(it, &block) }
      end

      def built_text?(node)
        node.is_a?(Prism::InterpolatedStringNode) ||
          (node.is_a?(Prism::CallNode) && %i[+ % <<].include?(node.name) && (node.receiver.is_a?(Prism::StringNode) || built_text?(node.receiver)))
      end
    end
  end
end
