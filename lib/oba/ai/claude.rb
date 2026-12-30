Oba::AI.install!("anthropic")

module Oba
  module AI
    # Claude, through the Messages API.
    module Claude
      FINISH = { end_turn: :complete, stop_sequence: :complete, tool_use: :tool, pause_turn: :tool, refusal: :refused }.freeze

      class << self
        def call(model:, system:, max_tokens:, tools:, options:, messages:, output:, &on_text)
          request = { model:, max_tokens:, messages:, **options }
          request[:system_] = system if system
          request[:tools] = tools.map { definition(it) } + Array(options[:tools]) if tools.any?
          request[:output_config] = { **options.fetch(:output_config, {}), format: { type: "json_schema", schema: output.to_json_schema } } if output
          # `betas:` only works on the beta address.
          stream = (options[:betas] ? client.beta.messages : client.messages).stream(request)
          stream.text.each { |piece| on_text&.call(piece) }
          reply(stream.accumulated_message)
        ensure
          stream&.close # also when the visitor left, so the answer stops costing money
        end

        def results(list)
          return [] if list.empty? # Claude paused and only wants to continue
          [{ "role" => "user", "content" => list.map { |call, text, failed| { "type" => "tool_result", "tool_use_id" => call.id, "content" => text, "is_error" => failed } } }]
        end

        def client
          @client ||= begin
            key = Oba.settings.anthropic_api_key
            key ? Anthropic::Client.new(api_key: key) : Anthropic::Client.new
          end
        end

        private

        def definition(tool) = { name: tool.tool_name, description: tool.about, input_schema: tool.input.to_json_schema, strict: true }

        def reply(message)
          # The next request must repeat these blocks exactly, including the ones without text.
          content = ::JSON.parse(message.content.to_json)
          usage = message.usage
          cached = usage.cache_read_input_tokens.to_i
          Reply.new(
            messages: [{ "role" => "assistant", "content" => content }],
            text: content.select { it["type"] == "text" }.map { it["text"] }.join,
            calls: content.select { it["type"] == "tool_use" }.map { Call.new(it["id"], it["name"], it["input"]) },
            finish: FINISH.fetch(message.stop_reason, :cut_off),
            usage: { input: usage.input_tokens + cached + usage.cache_creation_input_tokens.to_i, cached:, output: usage.output_tokens }
          )
        end
      end
    end
  end
end
