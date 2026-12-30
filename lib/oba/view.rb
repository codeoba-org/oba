module Oba
  # HTML templates for the admin panel and the debug page. Output is escaped unless `<%==` is used.
  module View
    class Scope
      def initialize(locals) = locals.each { |name, value| define_singleton_method(name) { value } }
      def h(text) = Rack::Utils.escape_html(text.to_s)
    end

    class << self
      def render(name, layout: nil, **locals)
        body = file(File.join(__dir__, "views/#{name}.html.erb"), Scope.new(locals))
        layout ? render(layout, **locals, body:) : body
      end

      # The styles that the debug page and the admin panel share.
      def style = @style ||= File.read(File.join(__dir__, "views/style.css"))

      # Runs one template file with `self` set to the given object. `escape: false` is for plain text.
      def file(path, scope, escape: true)
        source = Erubi::Engine.new(File.read(path), escape:, freeze: true).src
        scope.instance_eval(source, path)
      end
    end
  end
end
