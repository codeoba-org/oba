module Oba
  # Writes web/oba.gen.ts from the `show` lines and `input` blocks, so Svelte knows what Ruby sends.
  module Types
    class << self
      def path(app) = app.path("web/oba.gen.ts")

      def write(app)
        return unless app.website?
        text = generate(app)
        return if File.exist?(path(app)) && File.read(path(app)) == text
        File.write(path(app), text)
      end

      def current?(app) = !app.website? || File.exist?(path(app)) && File.read(path(app)) == generate(app)

      def generate(app)
        pages = app.router.routes.select(&:component).to_h { [it.component, it.handler.fields] }
        actions = app.router.routes.select { it.side == :web && it.component.nil? && it.handler <= Action }
          .to_h { ["#{it.method} #{it.pattern}", it.handler.input] }
        shared = app.router.shared ? app.router.shared.fields.to_typescript : "Record<string, never>"
        <<~TS
          // Written by oba from the `show` lines and `input` blocks. Don't edit it. Commit it.

          export interface Pages {
          #{pages.map { |name, fields| "  #{name.to_json}: #{fields.to_typescript("  ")}" }.join("\n")}
          }

          export interface Inputs {
          #{actions.map { |name, fields| "  #{name.to_json}: #{fields.to_typescript("  ", input: true)}" }.join("\n")}
          }

          export type SharedProps = #{shared}

          export type PageProps<Name extends keyof Pages> = Pages[Name]
          export type ActionInput<Name extends keyof Inputs> = Inputs[Name]
        TS
      end
    end
  end
end
