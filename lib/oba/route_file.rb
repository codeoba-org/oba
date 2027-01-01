module Oba
  # Turns a short file such as web/notes/page.rb into a handler class, so that the file itself needs no class line.
  # The words in it (access, show, load, run, ...) are the class methods in handler.rb.
  module RouteFile
    # `kind :live` on a line of its own picks another handler than the usual one.
    KINDS = {
      raw: -> { Endpoint },
      stream: -> { Endpoint },
      live: -> { LiveStream },
      socket: -> { WebSocket },
      mcp: -> { MCP },
      payment_webhook: -> { Payments::Webhook }
    }.freeze

    class << self
      # `file` is relative to the app's folder. `usual` is the handler for files without a `kind` line.
      def load(file, usual)
        path = Oba.app!.path(file)
        source = File.read(path)
        Class.new(base(file, source, usual)) do
          set_temporary_name(file) # shown in error messages
          @file = file
          RouteFile.evaluate(self, source, path)
        end
      end

      private

      def base(file, source, usual)
        kind = source[/^kind :(\w+)/, 1] or return usual
        KINDS.fetch(kind.to_sym) { raise SetupError.new("#{file} has an unknown kind: #{kind}", hint: "Use #{KINDS.keys.map(&:inspect).join(", ")}.") }.call
      end
    end
  end
end

# Outside `module Oba`, so that names in the app's files never mean something inside oba by accident.
def (Oba::RouteFile).evaluate(oba_class, oba_source, oba_path) = oba_class.class_eval(oba_source, oba_path, 1)
