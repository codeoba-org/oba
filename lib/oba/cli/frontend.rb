require "open3"

module Oba
  module CLI
    # The parts of the command line that need Node: copying oba's Svelte code, building and checking.
    module Frontend
      SOURCE = File.expand_path("../../../client", __dir__)

      class << self
        # oba's own Svelte code lives in the gem. The app gets a copy in .oba/, so both always match.
        def copy_client(root)
          target = File.join(root, ".oba/client")
          files = Dir.children(SOURCE).sort
          same = Dir.exist?(target) && Dir.children(target).sort == files && files.all? { FileUtils.identical?(File.join(SOURCE, it), File.join(target, it)) }
          return if same
          FileUtils.rm_rf(target)
          FileUtils.mkdir_p(target)
          FileUtils.cp(files.map { File.join(SOURCE, it) }, target)
        end

        # An app with only an API has emails, but nothing for the browser.
        def build(root, ssr: true)
          copy_client(root)
          UI.step("Building the browser files") { vite(root, "build") } if website?(root)
          UI.step("Building the server files") { vite(root, "build", "--ssr") } if ssr
        end

        def website?(root) = Dir[File.join(root, "web/**/*.svelte")].any?
        def installed?(root) = File.exist?(File.join(root, "node_modules/.bin/vite"))

        # [what is wrong, details, what to do]
        def missing(root)
          return ["The npm packages are not installed", nil, "Run: npm install"] if File.exist?(File.join(root, "package.json"))
          ["This app has Svelte files, but no package.json", nil, "Make a new app with `oba new`, and copy its package.json, tsconfig.json and vite.config.ts."]
        end

        def vite(root, *args)
          title, details, hint = missing(root) unless installed?(root)
          raise SetupError.new(title, details, hint:) if title
          command = [File.join(root, "node_modules/.bin/vite"), *args]
          out, status = Open3.capture2e({ "NODE_ENV" => "production" }, *command, chdir: root)
          puts out if UI.verbose
          raise SetupError.new("The frontend could not be built", out.lines.last(30).join) unless status.success?
        end
      end
    end
  end
end
