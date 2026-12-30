require "io/console"

module Oba
  module CLI
    # One question in a box. Its subclasses at the end of this file decide what is inside and what the keys do.
    # The box is drawn again after every key. Commands use them through UI.ask, UI.choose and UI.yes?.
    class Prompt
      WIDTH = 60

      attr_reader :value

      def initialize(label, hint: nil)
        @label = label
        @hint = hint
        @lines = 0 # how many lines the last drawing took
      end

      def run
        UI.gap
        print "\e[?25l" # hides the cursor, because the box draws its own
        # Raw for the whole question, so that fast typing and pasting don't get lost between two keys.
        $stdin.raw do |keyboard|
          draw(:open)
          until @finished
            key = read_key(keyboard)
            stop if [nil, "\u0003", "\u0004", "\e"].include?(key)
            @problem = nil
            press(key)
            draw(@finished ? :finished : :open)
          end
        end
        value
      ensure
        UI.gap = true # the empty line under a finished box
        print "\e[?25h"
      end

      private

      def finish = @finished = true

      def stop
        draw(:stopped)
        raise UI::Cancelled
      end

      # An arrow key arrives as several letters, such as "\e[A".
      def read_key(keyboard)
        key = keyboard.getc
        return key unless key == "\e" && keyboard.wait_readable(0.05)
        key += keyboard.getc
        key += keyboard.getc until key.match?(/\A\e(\[[\d;]*[A-Za-z~]|O[A-Za-z]|[^\[O])\z/)
        key
      end

      def draw(state)
        color = { open: @problem ? :yellow : :accent, finished: :soft, stopped: :red }.fetch(state)
        lines = [top(color), *(state == :open ? body : [answer]).map { side(it, color) }, UI.paint("└#{"─" * (inner + 2)}┘", color)]
        lines.concat(note(state))
        # Raw mode needs "\r\n". Goes back to the first line of the old drawing and replaces it.
        print "#{"\e[#{@lines}A" if @lines > 0}\r\e[J#{lines.map { "  #{it}\r\n" }.join}"
        @lines = lines.size
      end

      def top(color)
        label = UI.clip(@label, inner - 1)
        "#{UI.paint("┌", color)} #{UI.paint(label, color == :soft ? :soft : :bold)} #{UI.paint("#{"─" * (inner - UI.width(label))}┐", color)}"
      end

      def side(text, color) = "#{UI.paint("│", color)} #{text}#{" " * [inner - UI.width(text), 0].max} #{UI.paint("│", color)}"

      def note(state)
        return [""] if state != :open || !(@problem || @hint)
        text, color = @problem ? ["⚠ #{@problem}", :yellow] : [@hint, :soft]
        UI.wrap(text, inner + 2).map { UI.paint(it, color) }
      end

      # The space for text inside the box. A long question makes it wider, but never wider than the window.
      def inner = [[WIDTH, UI.width(@label) + 1].max, UI.columns - 8].min.clamp(10..)
    end

    # A line of text. `check` returns what is wrong with an answer, or nil.
    class TextPrompt < Prompt
      def initialize(label, default: nil, hint: nil, check: nil)
        super(label, hint:)
        @default = default
        @check = check
        @letters = []
        @at = 0
      end

      def value = @letters.empty? ? @default.to_s : @letters.join.strip

      private

      def press(key)
        case key
        when "\r", "\n" then (@problem = problem) || finish
        when "\u007F", "\b" then @letters.delete_at(@at -= 1) if @at > 0
        when "\e[3~" then @letters.delete_at(@at)
        when "\e[D", "\eOD" then @at -= 1 if @at > 0
        when "\e[C", "\eOC" then @at += 1 if @at < @letters.size
        when "\u0001", "\e[H", "\eOH" then @at = 0
        when "\u0005", "\e[F", "\eOF" then @at = @letters.size
        when "\u0015" then @letters.shift(@at).then { @at = 0 }
        when /\A[[:print:]]\z/ then @letters.insert(@at, key).then { @at += 1 }
        end
      end

      def problem = value.empty? ? "Please write an answer." : @check&.call(value)
      def answer = UI.clip(value, inner)

      def body
        return [cursor(@default.to_s[0] || " ") + UI.paint(UI.clip(@default.to_s[1..].to_s, inner - 1), :soft)] if @letters.empty?
        # A text that is longer than the box scrolls, so that the cursor stays visible.
        from = 0
        from += 1 while UI.width(@letters[from...@at].join) > inner - 2
        before = @letters[from...@at].join
        under = @letters[@at] || " "
        after = +""
        @letters[(@at + 1)..].to_a.each { |letter| UI.width(before + under + after + letter) > inner ? break : after << letter }
        [before + cursor(under) + after]
      end

      def cursor(letter) = "\e[7m#{letter}\e[27m"
    end

    # A list. Every choice is [label, value] or [label, value, note]. With `many`, Space marks and the value is a list.
    class ChoicePrompt < Prompt
      def initialize(label, choices, default:, many: false, hint: nil)
        super(label, hint: hint || (many ? "Space marks, Enter continues." : nil))
        @choices = choices
        @many = many
        @marked = choices.map { many && default.include?(it[1]) }
        @at = many ? 0 : choices.index { it[1] == default } || 0
      end

      def value = @many ? chosen.map { it[1] } : @choices[@at][1]

      private

      def chosen = @many ? @choices.select.with_index { |_, i| @marked[i] } : [@choices[@at]]
      def answer = chosen.empty? ? "None" : UI.clip(chosen.map(&:first).join(", "), inner)

      def press(key)
        case key
        when "\e[B", "\eOB", "\e[C", "\eOC", "j", "\t" then @at = (@at + 1) % @choices.size
        when "\e[A", "\eOA", "\e[D", "\eOD", "k", "\e[Z" then @at = (@at - 1) % @choices.size
        when " " then @marked[@at] = !@marked[@at] if @many
        when "\r", "\n" then finish
        end
      end

      def body
        longest = @choices.map { UI.width(it[0]) }.max
        @choices.each_with_index.map do |(label, _, note), i|
          here = i == @at
          mark = @many ? (@marked[i] ? "◼" : "◻") : (here ? "●" : "○")
          text = "#{here ? "›" : " "} #{mark} #{label}"
          text = here ? UI.paint(text, :accent) : text
          next text unless note
          space = longest - UI.width(label) + 2
          text + " " * space + UI.paint(UI.clip(note, [inner - 6 - longest, 0].max), :soft)
        end
      end
    end

    class YesPrompt < Prompt
      def initialize(label, default: true, hint: nil)
        super(label, hint:)
        @yes = default
      end

      def value = @yes

      private

      def answer = @yes ? "Yes" : "No"

      def press(key)
        case key
        when "y", "Y" then @yes = true
        when "n", "N" then @yes = false
        when "\r", "\n" then finish
        when "\e[A", "\e[B", "\e[C", "\e[D", "\eOA", "\eOB", "\eOC", "\eOD", "\t", " ", "h", "l" then @yes = !@yes
        end
      end

      def body = [[["Yes", true], ["No", false]].map { |label, yes| yes == @yes ? UI.paint("● #{label}", :accent) : UI.paint("○ #{label}", :soft) }.join("   ")]
    end
  end
end
