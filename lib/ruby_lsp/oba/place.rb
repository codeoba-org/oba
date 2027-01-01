require "prism"
require_relative "words"

module RubyLsp
  module Oba
    # Knows where in an app's file the cursor is, and so which words fit there.
    # It only reads text. The app never runs for this.
    class Place
      include Words

      Suggestion = Struct.new(:label, :insert, :about, :replace) # `replace` is the symbol to write over

      FIELD_BLOCKS = %i[input params query settings object list].freeze
      CODE_BLOCKS = %i[run load listen receive tools paid problem].freeze
      FORMS = %w[post put patch delete].freeze

      # `file` is the path in the app, such as "web/notes/page.rb". `offset` counts bytes.
      def initialize(file, source, offset)
        @file = file
        @source = source
        @offset = offset
        @program = Prism.parse(source).value
        @around = around(@program)
      end

      # `node` is the piece of code under the cursor.
      def suggestions(node)
        return [] unless kind
        return values_of(node.receiver).map { |name, line| Suggestion.new(name, name, line) } if node.receiver
        return symbols(node) if node.arguments && words.key?(node.name)
        [*options, *words.map { |name, (insert, about)| Suggestion.new(name.to_s, insert, about) }]
      end

      # The explanation of a word, or nil.
      def about(node)
        return unless kind
        return values_of(node.receiver).to_h[node.name.to_s] if node.receiver
        words.dig(node.name, 1)
      end

      # What this file is, from its name and its `kind` line.
      def kind
        @kind ||= case @file
        when "app.rb" then :app
        when "web/shared.rb" then :shared
        when %r{\Atest/.*_test\.rb\z} then :test
        when %r{\Ajobs/} then :job
        when %r{\Aai/} then :tool
        when %r{\A(web|api)/(?:.*/)?(\w+)\.rb\z}
          side, name = $1, $2
          special = @source[/^kind :(\w+)/, 1]
          if special then { "live" => :live, "socket" => :socket, "mcp" => :mcp, "payment_webhook" => :payments }.fetch(special, :endpoint)
          elsif side == "api" then (FORMS + ["get"]).include?(name) ? :api : nil
          elsif name == "page" then :page
          elsif name == "get" then :endpoint
          elsif FORMS.include?(name) then :form
          end
        end
      end

      # The words that can be used where the cursor is.
      def words
        @words ||= case spot
        when :fields then FIELDS
        when :admin then ADMIN
        when :middleware then APP.slice(:use)
        when :code then code_words
        else top_words
        end
      end

      private

      def top_words
        case kind
        when :page then { **ROUTE.except(:kind), **SHOW, **LOAD, **PAGE }
        when :form then { **ROUTE, **INPUT, **RUN }
        when :api then { **ROUTE, **INPUT, **SHOW, **RUN, **STATUS }
        when :endpoint then { **ROUTE, **INPUT, **RUN }
        when :live then { **ROUTE, **LISTEN }
        when :socket then { **ROUTE, **LISTEN, **RECEIVE }
        when :mcp then { **ROUTE, **MCP }
        when :payments then { **ROUTE.slice(:access, :kind), **PAYMENTS }
        when :shared then { **SHOW, **LOAD }
        when :app then APP.except(:use)
        when :job then JOB
        when :tool then { **TOOL, **INPUT }
        when :test then {}
        end
      end

      def code_words
        route = { **HELPERS, **VISITOR, **REQUEST }
        case kind
        when :page then { **route, **REDIRECT }
        when :form then { **route, **REDIRECT, **SENT }
        when :api then { **route, **SENT }
        when :endpoint then { **route, **REDIRECT, **SENT, **ENDPOINT }
        when :live, :mcp then route
        when :socket then { **route, **SOCKET }
        when :payments then HELPERS
        when :shared then { **HELPERS, **VISITOR }
        when :job then HELPERS
        when :tool then SENT.slice(:input)
        when :test then TEST
        else {}
        end
      end

      # The innermost block that has a meaning decides. Others, such as `each do`, don't change anything.
      def spot
        @around.reverse_each do |node|
          return :code if node.is_a?(Prism::DefNode)
          next unless node.is_a?(Prism::CallNode) && covers?(node.block)
          return :fields if fields_block?(node)
          next if node.receiver
          return :code if CODE_BLOCKS.include?(node.name)
          return node.name if kind == :app && %i[admin middleware].include?(node.name)
        end
        :top
      end

      def fields_block?(call)
        call.receiver ? call.name == :new && call.receiver.slice.end_with?("Fields") : FIELD_BLOCKS.include?(call.name)
      end

      # `limit 30, p`: the options of the word that the cursor stands behind.
      def options
        call = @around.reverse.find { it.is_a?(Prism::CallNode) && covers?(it.arguments) } or return []
        return [] if call.receiver || !words.key?(call.name)
        used = pairs(call).map { it.key.slice.delete_suffix(":") }
        (OPTIONS.fetch(call.name, []) - used).map { Suggestion.new("#{it}:", "#{it}: ", "An option of `#{call.name}`.") }
      end

      # `access :us`: the editor doesn't tell a plugin where in the line the cursor is. The symbol that isn't
      # a complete name yet must be the one that is being written.
      def symbols(call)
        plain = call.arguments.arguments.grep(Prism::SymbolNode).map { [call.name.to_s, it] }
        named = pairs(call).select { it.value.is_a?(Prism::SymbolNode) }.map { ["#{call.name} #{it.key.slice.delete_suffix(":")}", it.value] }
        (plain + named).each do |place, symbol|
          names = call.name == :show ? SHOW_TYPES : SYMBOLS[place]
          names += fields_of(:input).map(&:first) if place == "limit by"
          next if names.nil? || names.include?(symbol.unescaped)
          return names.map { Suggestion.new(":#{it}", ":#{it}", nil, symbol) }
        end
        []
      end

      def pairs(call) = call.arguments.arguments.grep(Prism::KeywordHashNode).flat_map(&:elements).grep(Prism::AssocNode)

      # `input.`, `params.` and `query.` have the fields of this file. Returns [name, how it is declared].
      def values_of(receiver)
        return [] unless receiver.is_a?(Prism::CallNode) && receiver.receiver.nil? && receiver.arguments.nil?
        return [] unless %i[input params query].include?(receiver.name) && spot == :code
        fields = fields_of(receiver.name)
        fields += @file.scan(%r{/_(\w+)(?=/)}).flatten.map { [it, "From the folder `_#{it}`."] } if receiver.name == :params
        fields.uniq(&:first)
      end

      def fields_of(name)
        block = calls(@program).find { it.name == name && it.receiver.nil? && it.block.is_a?(Prism::BlockNode) }&.block
        fields = block&.body ? block.body.body.grep(Prism::CallNode) : []
        fields.filter_map do |field|
          first = field.arguments&.arguments&.first
          [first.unescaped, "```ruby\n#{field.slice.lines.first.chomp}\n```"] if FIELDS.key?(field.name) && first.is_a?(Prism::SymbolNode)
        end
      end

      def calls(node) = node.compact_child_nodes.flat_map { [it, *calls(it)] }.grep(Prism::CallNode)

      # All pieces of code that the cursor is in, from the outside to the inside.
      def around(node)
        inner = node.compact_child_nodes.find { covers?(it) }
        inner ? [node, *around(inner)] : [node]
      end

      def covers?(node) = node && node.location.start_offset <= @offset && @offset < node.location.end_offset
    end
  end
end
