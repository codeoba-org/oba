# Suggestions and explanations for oba's words, in every editor that uses ruby-lsp.
# ruby-lsp finds this file by its name in the gems of the app's Gemfile. The framework itself never loads it.
RubyLsp::Addon.depend_on_ruby_lsp!(">= 0.23", "< 0.27")

require_relative "../../oba/version"
require_relative "place"

module RubyLsp
  module Oba
    class Addon < ::RubyLsp::Addon
      def name = "oba"
      def version = ::Oba::VERSION
      def deactivate = nil

      def activate(global_state, _outgoing_queue)
        @root = global_state.workspace_path
        @encoding = global_state.encoding
      end

      def create_completion_listener(response, node_context, dispatcher, uri)
        file = file_of(uri.to_standardized_path) or return
        dispatcher.register(Suggest.new(response, file, @encoding), :on_call_node_enter)
      end

      # ruby-lsp doesn't tell a plugin which file a hover is in, but its own hover listener knows.
      # If that ever changes, the explanations stop and everything else goes on.
      def create_hover_listener(response, _node_context, dispatcher)
        own = dispatcher.listeners.fetch(:on_call_node_enter, []).grep(Listeners::Hover).first
        file = file_of(own&.instance_variable_get(:@path)) or return
        dispatcher.register(Explain.new(response, file), :on_call_node_enter)
      end

      private

      # "web/notes/page.rb", or nil for a file outside of the app.
      def file_of(path) = (path.delete_prefix("#{@root}/") if path&.start_with?("#{@root}/"))
    end

    # Adds oba's words to the list of suggestions.
    class Suggest
      def initialize(response, file, encoding)
        @response = response
        @file = file
        @encoding = encoding
      end

      def on_call_node_enter(node)
        place = Place.new(@file, node.source_lines.join, node.message_loc&.start_offset || node.location.start_offset)
        place.suggestions(node).each { @response << item(it) }
      end

      private

      def item(suggestion)
        Interface::CompletionItem.new(
          label: suggestion.label,
          label_details: Interface::CompletionItemLabelDetails.new(description: "oba"),
          kind: suggestion.replace ? Constant::CompletionItemKind::ENUM_MEMBER : Constant::CompletionItemKind::KEYWORD,
          documentation: suggestion.about && Interface::MarkupContent.new(kind: "markdown", value: suggestion.about),
          sort_text: "0#{suggestion.label}", # before Ruby's own methods
          insert_text: suggestion.insert,
          insert_text_format: Constant::InsertTextFormat::SNIPPET,
          text_edit: suggestion.replace && Interface::TextEdit.new(range: range(suggestion.replace.location), new_text: suggestion.insert),
          data: { skip_resolve: true } # everything is already here
        )
      end

      def range(place)
        Interface::Range.new(
          start: Interface::Position.new(line: place.start_line - 1, character: place.start_code_units_column(@encoding)),
          end: Interface::Position.new(line: place.end_line - 1, character: place.end_code_units_column(@encoding))
        )
      end
    end

    # Shows what one of oba's words does.
    class Explain
      def initialize(response, file)
        @response = response
        @file = file
      end

      def on_call_node_enter(node)
        text = Place.new(@file, node.source_lines.join, node.message_loc&.start_offset || node.location.start_offset).about(node)
        @response.push("**oba**: #{text}", category: :documentation) if text
      end
    end
  end
end
