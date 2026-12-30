Oba::AI.install!("openai")

module Oba
  module AI
    # OpenAI, through the Responses API. Nothing is stored there, so the whole history is sent each time.
    module OpenAI
      class << self
        def call(model:, system:, max_tokens:, tools:, options:, messages:, output:, &on_text)
          request = { model:, max_output_tokens: max_tokens, input: messages, store: false, include: ["reasoning.encrypted_content"], **options }
          request[:instructions] = system if system
          request[:tools] = tools.map { definition(it) } + Array(options[:tools]) if tools.any?
          request[:text] = { **options.fetch(:text, {}), format: { type: "json_schema", name: "answer", schema: output.to_json_schema, strict: true } } if output
          stream = client.responses.stream(request)
          last = nil
          stream.each do |event|
            case event.type
            when :"response.output_text.delta" then on_text&.call(event.delta)
            when :"response.completed", :"response.incomplete" then last = event.response
            when :"response.failed" then raise "OpenAI could not answer: #{event.response.error&.message}"
            when :error then raise "OpenAI could not answer: #{event.message}"
            end
          end
          raise "OpenAI stopped before the answer was complete" unless last
          reply(last)
        ensure
          stream&.close # also when the visitor left
        end

        def results(list) = list.map { |call, text, _| { "type" => "function_call_output", "call_id" => call.id, "output" => text } }

        def client
          @client ||= begin
            key = Oba.settings.openai_api_key
            raise SetupError.new("OPENAI_API_KEY is missing", hint: "Put it in .env.") unless key
            ::OpenAI::Client.new(api_key: key)
          end
        end

        private

        def definition(tool) = { type: "function", name: tool.tool_name, description: tool.about, parameters: tool.input.to_json_schema, strict: true }

        def reply(response)
          items = ::JSON.parse(response.output.to_json)
          parts = items.select { it["type"] == "message" }.flat_map { it["content"] }
          calls = items.select { it["type"] == "function_call" }
          usage = response.usage
          Reply.new(
            messages: items,
            text: parts.select { it["type"] == "output_text" }.map { it["text"] }.join,
            calls: calls.map { Call.new(it["call_id"], it["name"], arguments(it["arguments"])) },
            finish: finish(response, parts, calls),
            usage: { input: usage.input_tokens, cached: usage.input_tokens_details.cached_tokens, output: usage.output_tokens }
          )
        end

        def finish(response, parts, calls)
          return :refused if parts.any? { it["type"] == "refusal" } || response.incomplete_details&.reason == :content_filter
          return :cut_off if response.status == :incomplete
          calls.any? ? :tool : :complete
        end

        def arguments(text)
          ::JSON.parse(text)
        rescue ::JSON::ParserError
          {} # then the tool's own check reports what is missing
        end
      end
    end
  end
end
