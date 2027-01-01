module Oba
  module CLI
    # `oba add`: writes small starter files. You own them afterwards.
    class Add
      KINDS = %w[page api model migration job mail].freeze
      NAME = %r{\A_?[a-zA-Z][\w]*(/_?[a-z][\w]*)*\z}
      FEATURES = %w[stripe polar ai mcp skills].freeze # ready-made files, without a name
      SKILLS = File.expand_path("../../../skills", __dir__)
      SKILL_FOLDERS = %w[.claude/skills .agents/skills].freeze # Claude Code reads the first one, other agents the second

      EXAMPLES = { "page" => "blog/_slug", "api" => "notes", "model" => "post", "migration" => "add_color_to_notes", "job" => "clean_up", "mail" => "invoice" }.freeze
      NOTES = { "page" => "a Svelte page and its test", "api" => "a JSON address and its test", "model" => "a model and its table",
        "migration" => "a change to the database", "job" => "work in the background", "mail" => "an email",
        "stripe" => "payments with Stripe", "polar" => "payments with Polar, which also handles sales tax", "ai" => "answers from Claude", "mcp" => "tools for Claude Code, Cursor and others", "skills" => "what AI agents should know about oba" }.freeze

      METHODS = [["GET", "get", "reads something"], ["POST", "post", "creates something"], ["PUT", "put", "replaces something"],
        ["PATCH", "patch", "changes a part of something"], ["DELETE", "delete", "deletes something"]].freeze

      # `kind`, `name` and `method` may be nil. Then it asks.
      def initialize(root, kind, name, method: nil)
        @website = Frontend.website?(root) # not in apps made with --api
        kind ||= ask_kind or raise SetupError.new("What should oba add?", hint: "Use #{(KINDS + FEATURES).join(", ")}, such as: oba add model post")
        raise SetupError.new("oba can't add #{kind}", hint: "Use #{(KINDS + FEATURES).join(", ")}.") unless (KINDS + FEATURES).include?(kind)
        @root = root
        @kind = kind
        raise SetupError.new("This app is only an API, so it has no pages", hint: "Add an address that answers with JSON: oba add api #{name || "example"}") if kind == "page" && !@website
        return if FEATURES.include?(kind)
        name ||= ask_name or raise SetupError.new("The #{kind} needs a name", hint: "For example: oba add #{kind} example")
        @name = name.delete_prefix("/").delete_suffix("/").tr("-", "_")
        raise SetupError.new("#{name} can't be used as a name", hint: "Use a-z, 0-9, _ and /, such as blog/_slug.") unless @name.match?(NAME)
        @method = method || UI.choose("Which method?", METHODS, default: "get") if kind == "api"
      end

      def run = send(@kind)

      private

      def ask_kind
        kinds = KINDS + FEATURES - (@website ? [] : ["page"])
        UI.choose("What do you want to add?", kinds.map { [it.capitalize.sub("Api", "API").sub("Ai", "AI").sub("Mcp", "MCP"), it, NOTES[it]] }, default: nil)
      end

      def ask_name
        UI.ask("What is the name of the #{@kind}?", hint: "For example #{EXAMPLES[@kind]}") do |name|
          "Use a-z, 0-9, _ and /, such as #{EXAMPLES[@kind]}." unless name.delete_prefix("/").delete_suffix("/").tr("-", "_").match?(NAME)
        end
      end

      def camel(text) = text.split("_").map { it[0].to_s.upcase + it[1..].to_s }.join
      def snake(text) = text.gsub(/([a-z\d])([A-Z])/, '\1_\2').downcase
      def parts = @name.split("/")
      def url = "/" + parts.map { it.start_with?("_") ? ":#{it.delete_prefix("_")}" : it.tr("_", "-") }.join("/")

      def page
        create "web/#{@name}/page.rb", <<~RUBY
          # GET #{url}
          access :user

          show title: :string

          load do
            { title: "#{camel(parts.last)}" }
          end
        RUBY
        create "web/#{@name}/page.svelte", <<~SVELTE
          <script lang="ts">
            import { Seo } from '$oba'
            import type { PageProps } from '$oba/types'

            let { title }: PageProps<'#{@name}'> = $props()
          </script>

          <Seo {title} />

          <h1>{title}</h1>
        SVELTE
        create "test/#{@name.tr("/", "_").squeeze("_")}_test.rb", <<~RUBY
          require_relative "test_helper"

          class #{parts.map { camel(it) }.join}PageTest < Oba::Test
            def test_it_opens
              login create_user
              get "#{url.gsub(/:\w+/, "example")}"
              assert_status 200
              assert_equal "#{camel(parts.last)}", props[:title]
            end
          end
        RUBY
        UI.next_steps("open http://localhost:3000#{url}")
      end

      def api
        create "api/#{@name}/#{@method}.rb", "# #{@method.upcase} /api#{url}\n#{api_code}"
        address = "/api#{url.gsub(/:\w+/, "example")}"
        call = "#{@method} \"#{address}\"#{', { name: "Example" }' if sends_data?}"
        create "test/api_#{@name.tr("/", "_").squeeze("_")}_#{@method}_test.rb", <<~RUBY
          require_relative "test_helper"

          class API#{parts.map { camel(it) }.join}#{@method.capitalize}Test < Oba::Test
            def test_it_needs_a_token
              #{call}
              assert_status 401
              use_api_token create_user
              #{call}
              assert_status #{{ "post" => 201, "delete" => 204 }.fetch(@method, 200)}
            end
          end
        RUBY
        UI.next_steps("try it at http://localhost:3000/_oba/api while oba dev runs")
      end

      def sends_data? = %w[post put patch].include?(@method)

      def api_code
        return <<~RUBY if @method == "get"
          show message: :string

          run do
            { message: "Hello" }
          end
        RUBY
        return <<~RUBY if @method == "delete"
          run do
            # Delete something here. Without a `show` line, the answer is an empty 204.
          end
        RUBY
        "#{"status 201\n\n" if @method == "post"}#{<<~RUBY}"
          input do
            string :name, required: true, max: 100
          end

          show name: :string

          run do
            { name: input.name }
          end
        RUBY
      end

      def model
        name = snake(@name)
        table = name.pluralize
        create "models/#{name}.rb", "class #{camel(name)} < ActiveRecord::Base\n  belongs_to :user\nend\n"
        migration("create_#{table}", <<~RUBY)
          create_table :#{table} do |t|
            t.belongs_to :user, null: false, foreign_key: { on_delete: :cascade }
            t.string :name, null: false
            t.timestamps
          end
        RUBY
      end

      def migration(name = snake(@name), text = "# add_column :notes, :color, :string\n")
        create "migrations/#{Time.now.utc.strftime("%Y%m%d%H%M%S")}_#{name}.rb", text
        UI.next_steps("edit the file, then run: oba migrate")
      end

      def job
        create "jobs/#{snake(@name)}.rb", <<~RUBY
          # Start it with: #{camel(@name)}.later
          class #{camel(@name)} < Oba::Job
            def call
            end
          end
        RUBY
      end

      def mail
        name = snake(@name)
        create "mail/#{name}.svelte", <<~SVELTE
          <script lang="ts">
            let { name }: { name: string } = $props()
          </script>

          <p>Hello {name},</p>
        SVELTE
        UI.next_steps(%(send it from a job: send_mail "#{name}", to: user.email, subject: "Hello", name: "Ada"))
      end

      def stripe
        copy "payments"
        UI.next_steps(
          "bundle add stripe",
          %(add to app.rb: payments :stripe, plans: { pro: "price_..." }#{pricing}),
          "put STRIPE_SECRET_KEY and STRIPE_WEBHOOK_SECRET in .env",
          "oba migrate"
        )
      end

      # The same files as for Stripe.
      def polar
        copy "payments"
        UI.next_steps(
          %(add to app.rb: payments :polar, plans: { pro: "your product ID" }#{pricing}),
          "put POLAR_ACCESS_TOKEN and POLAR_WEBHOOK_SECRET in .env",
          "oba migrate"
        )
      end

      def pricing = (', pricing: "https://your-app.com/pricing"' unless @website)

      def ai
        copy "ai"
        UI.next_steps("bundle add anthropic", "ant auth login, or put ANTHROPIC_API_KEY in .env", @website ? "open http://localhost:3000/ask" : "send a question to POST /api/ask")
      end

      def mcp
        copy "mcp"
        UI.next_steps("bundle add mcp", "oba migrate", "oba dev", "claude mcp add --transport http my-app http://localhost:3000/api/mcp",
          ["type /mcp in Claude Code", "opens the browser, where you log in"])
      end

      # The same files for every agent, because they don't all look in the same folder.
      def skills
        files = SKILL_FOLDERS.product(Dir.glob("**/*.md", base: SKILLS).sort).to_h { |folder, file| ["#{folder}/#{file}", File.join(SKILLS, file)] }
        create_all(files)
        UI.next_steps("commit the files, so that everybody in the project has them")
      end

      def copy(feature)
        create_all(["shared", @website ? "web" : "api"].reduce({}) do |all, part|
          from = File.expand_path("../../../templates/#{feature}/#{part}", __dir__)
          all.merge(Dir[File.join(from, "**/*")].select { File.file?(it) }.to_h { [it.delete_prefix("#{from}/"), it] })
        end)
      end

      # Writes all of them, or nothing if one exists.
      def create_all(files)
        taken = files.keys.find { File.exist?(File.join(@root, it)) }
        raise SetupError.new("#{taken} already exists", hint: "Nothing was changed.") if taken
        files.each { |path, file| create(path, File.read(file)) }
      end

      def create(path, text)
        file = File.join(@root, path)
        raise SetupError.new("#{path} already exists", hint: "Nothing was changed.") if File.exist?(file)
        FileUtils.mkdir_p(File.dirname(file))
        File.write(file, text)
        UI.row(path, "CREATED", :green)
      end
    end
  end
end
