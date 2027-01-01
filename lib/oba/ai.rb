module Oba
  # Claude and OpenAI behind one small interface.
  #   chat = Oba::AI.claude("claude-opus-5-5", system: "You help with notes.")
  #   answer = chat.ask("Shorten this: ...")
  #   answer.text if answer.complete?
  #
  # Give a block to receive the text while it is being written: chat.ask("Hi") { |piece| ... }
  module AI
    PROVIDERS = { claude: "oba/ai/claude", openai: "oba/ai/openai" }.freeze

    # finish: :complete, :cut_off (reached max_tokens), :refused or :too_many_tools. Check it before using the text.
    Answer = Struct.new(:text, :finish, :data, :usage, keyword_init: true) do
      def complete? = finish == :complete
    end

    # What a provider returns for one call. `messages` are its own messages, unchanged.
    Reply = Struct.new(:messages, :text, :calls, :finish, :usage, keyword_init: true)
    Call = Struct.new(:id, :name, :input)

    class << self
      def claude(model, **options) = Chat.new(:claude, model, **options)
      def openai(model, **options) = Chat.new(:openai, model, **options)

      def provider(name)
        return Fake if Oba.test?
        require PROVIDERS.fetch(name)
        name == :claude ? Claude : OpenAI
      end

      def install!(gem)
        require gem
      rescue LoadError
        raise SetupError.new("AI answers need the #{gem} gem", hint: "Run: bundle add #{gem}")
      end
    end

    # A conversation. Save `history` as JSON and pass it back to continue later.
    class Chat
      attr_reader :history

      # Other options go to the provider unchanged.
      def initialize(provider, model, system: nil, tools: [], history: [], max_tokens: 16_000, tool_rounds: 5, **options)
        @provider = provider
        @tools = tools.to_h { [it.class.tool_name, it] }
        @tool_rounds = tool_rounds
        @history = history.map { |entry| entry.transform_keys(&:to_s) }
        @request = { model:, system:, max_tokens:, tools: tools.map(&:class), options: }
      end

      # output: Oba::Fields.new { string :title } asks for typed data, found in `answer.data`.
      def ask(text, output: nil, &on_text)
        added = [own({ "role" => "user", "content" => text })]
        said = +""
        usage = Hash.new(0)
        finish = nil
        (@tool_rounds + 1).times do
          reply = AI.provider(@provider).call(messages: readable(@history + added), output:, **@request, &on_text)
          added.concat(reply.messages.map { own(it) })
          said << reply.text
          reply.usage.each { |name, count| usage[name] += count }
          finish = reply.finish
          break unless finish == :tool
          added.concat(results(reply.calls).map { own(it) })
        end
        finish = :too_many_tools if finish == :tool
        # A refused or unfinished turn would break the next question, so only good ones are kept.
        @history += added if finish == :complete || (finish == :cut_off && !said.empty?)
        data = read(said, output) if output && finish == :complete
        Oba.log.info("AI answer", model: @request[:model], finish:, **usage)
        Answer.new(text: said, finish:, data:, usage:)
      end

      private

      def own(message) = { "by" => @provider.to_s, "message" => message }

      # A provider only understands its own messages, so only the text of the other's is passed on.
      def readable(entries)
        entries.filter_map do |entry|
          next entry unless entry["by"]
          next entry["message"] if entry["by"] == @provider.to_s
          text = plain_text(entry["message"])
          { "role" => entry["message"]["role"], "content" => text } unless text.empty?
        end
      end

      def plain_text(message)
        content = message["content"]
        return content.to_s unless content.is_a?(Array)
        content.select { %w[text output_text].include?(it["type"].to_s) }.map { it["text"] }.join
      end

      def results(calls) = AI.provider(@provider).results(calls.map { |call| [call, *run(call)] })

      def run(call)
        tool = @tools[call.name] or return ["There is no tool with this name.", true]
        tool.use(call.input)
      end

      def read(text, output)
        data, errors = output.parse(::JSON.parse(text))
        return data if errors.empty?
        Oba.log.warn("the AI's data doesn't fit", errors:)
        nil
      rescue ::JSON::ParserError
        nil
      end
    end

    # Something the model may use, in the folder ai/. An MCP server offers the same tools to other programs.
    #   class SearchNotes < Oba::AI::Tool
    #     about "Finds notes of the current user by text"
    #     input { string :text, max: 100 }
    #
    #     def initialize(user) = @user = user
    #     def call = @user.notes.containing(input.text).limit(10).pluck(:text)
    #   end
    # Give it the current user, and let it reach only what that user may see.
    class Tool
      class << self
        def about(text = nil) = text ? @about = text : @about.to_s
        def input(&block) = block ? @input = Fields.new(&block) : @input || Fields.new
        def tool_name = name.gsub("::", "_").gsub(/([a-z\d])([A-Z])/, '\1_\2').downcase
      end

      def run(input)
        @input = input
        call
      end

      # Returns the text for the model, and whether the tool failed. The input is checked like a form,
      # because a visitor's text can influence what the model asks for.
      def use(values)
        input, errors = self.class.input.parse(values.transform_keys(&:to_s))
        return ["The input is wrong: #{::JSON.generate(errors)}", true] if errors.any?
        result = dup.run(input)
        [result.is_a?(String) ? result : ::JSON.generate(result), false]
      rescue ActiveRecord::RecordInvalid => e # a rule in the model, which the AI can follow in its next try
        ["Not saved: #{e.record.errors.full_messages.join(", ")}", true]
      rescue HTTPError, ActiveRecord::RecordNotFound
        ["Not found or not allowed.", true]
      rescue StandardError => e
        Oba.log.exception(e)
        ["The tool did not work.", true]
      end

      private

      def input = @input
    end

    # Answers in tests, so that they never cost money.
    #   Oba::AI::Fake.answers << "Hello"
    module Fake
      class << self
        def answers = @answers ||= []
        def asked = @asked ||= []
        def clear = [answers, asked].each(&:clear)

        def call(messages:, **request)
          asked << { messages:, **request }
          answer = answers.shift || raise(SetupError.new("This test asks the AI, but has no answer for it", hint: 'Add: ai_answers "Hello"'))
          return answer if answer.is_a?(Reply)
          answer = ::JSON.generate(answer) unless answer.is_a?(String)
          answer.scan(/\S+\s*/) { yield it } if block_given?
          Reply.new(messages: [{ "role" => "assistant", "content" => answer }], text: answer, calls: [], finish: :complete, usage: { input: 1, output: 1 })
        end

        def results(list) = list.map { |call, text, _| { "role" => "user", "content" => "#{call.name}: #{text}" } }
      end
    end
  end
end
