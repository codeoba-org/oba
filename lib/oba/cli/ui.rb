require "io/console"

module Oba
  module CLI
    # How the command line looks. Every command prints through this file.
    module UI
      COLORS = {
        accent: "38;5;209", green: "32", yellow: "33", red: "31", blue: "34", soft: "2", bold: "1",
        info: "48;5;209;38;5;16", warn: "43;30", error: "41;97" # badges
      }.freeze
      SPINNER = %w[⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏].freeze
      LOGO = <<~TEXT
         ██████╗ ██████╗  █████╗
        ██╔═══██╗██╔══██╗██╔══██╗
        ██║   ██║██████╔╝███████║
        ██║   ██║██╔══██╗██╔══██║
        ╚██████╔╝██████╔╝██║  ██║
         ╚═════╝ ╚═════╝ ╚═╝  ╚═╝
      TEXT
      LOGO_COLORS = [222, 216, 215, 209, 203, 167].freeze # from light to dark

      class Cancelled < StandardError; end

      class << self
        attr_accessor :verbose, :assume_yes
        attr_writer :gap # true when the last line is empty, so that there are never two

        def color? = $stdout.tty? && ENV["NO_COLOR"].to_s.empty? && ENV["TERM"] != "dumb" || ENV["FORCE_COLOR"] == "1"
        def ask? = $stdin.tty? && $stdout.tty? && ENV["TERM"] != "dumb" && !assume_yes
        def paint(text, color) = color? ? "\e[#{COLORS.fetch(color)}m#{text}\e[0m" : text.to_s
        def columns = $stdout.tty? && $stdout.winsize.last.nonzero? || 80

        # --- text ---

        def gap
          puts unless @gap
          @gap = true
        end

        def paragraph(text)
          gap
          puts text, ""
        end

        # The big name, or a small title where there is no screen to show it on.
        def logo(text)
          return title(text) unless $stdout.tty? && columns > 30
          gap
          LOGO.lines.zip(LOGO_COLORS) { |line, color| puts "  #{color? ? "\e[38;5;#{color}m#{line.chomp}\e[0m" : line.chomp}" }
          paragraph("\n  #{paint(text, :soft)}")
        end

        def title(text) = paragraph("  #{paint("oba", :accent)}  #{paint(text, :bold)}")
        def line(text)
          @gap = false
          puts "  #{text}"
        end

        def info(text) = paragraph("  #{badge("INFO", :info)} #{text}")
        def warn(text, note = nil) = paragraph("  #{badge("WARN", :warn)} #{text}#{"\n\n#{indent(paint(note, :soft), 4)}" if note}")

        # "web/notes/page.rb ............... DONE"
        def row(left, right, color = nil)
          @gap = false
          puts dotted(left, color ? paint(right, color) : right)
        end

        def next_steps(*steps)
          gap
          steps.each { |step, note| line("#{paint("➜", :accent)} #{paint(step, :bold)}#{"  #{paint(note, :soft)}" if note}") }
          gap
        end

        # What happened, where, and what to do. Goes to standard error.
        def error(title, details = nil, hint: nil)
          $stderr.puts "\n  #{badge("ERROR", :error)} #{title}"
          $stderr.puts "\n#{indent(details, 4)}" if details && !details.empty?
          $stderr.puts "\n#{hint.lines.map.with_index { |line, i| "  #{i.zero? ? paint("➜", :accent) : " "} #{line}" }.join}" if hint
          $stderr.puts
        end

        def indent(text, by) = text.to_s.lines.map { "#{" " * by}#{it}" }.join.chomp

        # How much space a text takes in the terminal. Colors take none, and Chinese letters and emoji take two.
        def width(text) = text.gsub(/\e\[[\d;]*m/, "").each_grapheme_cluster.sum { it.match?(/[\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}\p{Emoji_Presentation}]/) ? 2 : 1 }

        def clip(text, max)
          return text if width(text) <= max
          short = +""
          text.each_grapheme_cluster { |letter| width(short + letter) >= max ? break : short << letter }
          "#{short}…"
        end

        def wrap(text, max) = text.split.each_with_object([+""]) { |word, lines| width("#{lines.last} #{word}") > max && !lines.last.empty? ? lines << +word : lines.last << (lines.last.empty? ? "" : " ") << word }

        # Shows a spinner while the block works, then how long it took.
        def step(text)
          from = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          spinner = spin(text) if $stdout.tty? && !verbose
          result = yield
          stop(spinner)
          row(text, "#{paint(duration(Process.clock_gettime(Process::CLOCK_MONOTONIC) - from), :soft)} #{paint("DONE", :green)}")
          result
        rescue Exception => e
          stop(spinner)
          row(text, "FAIL", :red) if e.is_a?(StandardError)
          raise
        end

        # --- questions, drawn by prompt.rb ---

        # The block may look at the answer and return what is wrong with it.
        def ask(question, default: nil, hint: nil, &check)
          ask? ? TextPrompt.new(question, default:, hint:, check:).run : default
        end

        def yes?(question, default: true, hint: nil) = ask? ? YesPrompt.new(question, default:, hint:).run : default

        # Every choice is [label, value] or [label, value, note].
        def choose(question, choices, default:, many: false, hint: nil)
          ask? ? ChoicePrompt.new(question, choices, default:, many:, hint:).run : default
        end

        # For commands that can destroy data.
        def confirm!(what, name)
          warn what
          return if assume_yes
          raise SetupError.new("This needs your confirmation", hint: "Run it in a terminal, or add --yes.") unless ask?
          ask("Type #{name} to continue", hint: "Esc stops, and nothing is changed.") { "That is not #{name}." unless it == name }
        end

        # --- log lines during development ---

        def request_line(trace)
          color = trace.status >= 500 ? :red : (trace.status >= 400 ? :yellow : :green)
          queries = trace.queries.empty? ? "" : "#{trace.queries.size} #{trace.queries.size == 1 ? "query" : "queries"}"
          dotted("#{clock}  #{trace.method.ljust(6)} #{trace.path}", "#{paint(queries, :soft)}  #{"#{trace.ms.round}ms".rjust(6)}  #{paint(trace.status, color)}")
        end

        def log_line(level, message, data)
          mark = { "error" => paint("✗ ", :red), "warn" => paint("! ", :yellow) }.fetch(level, "")
          details = data.map { |k, v| k == :ms ? "#{v}ms" : (%i[job to at].include?(k) ? v : "#{k}=#{v}") }.join("  ")
          "  #{clock}  #{mark}#{message}  #{paint(details, :soft)}".rstrip
        end

        def clock = paint(Time.now.strftime("%H:%M:%S"), :soft)

        private

        def badge(word, color) = paint(" #{word} ", color)

        def dotted(left, right)
          space = [columns, 100].min - width(left) - width(right) - 6
          "  #{left} #{paint("." * [space, 2].max, :soft)} #{right}"
        end

        def duration(seconds) = seconds < 1 ? "#{(seconds * 1000).round}ms" : format("%.1fs", seconds)

        def spin(text)
          Thread.new do
            sleep 0.3 # quick steps don't flicker
            SPINNER.cycle { |frame| print "\r\e[2K  #{paint(frame, :accent)} #{text}"; sleep 0.08 }
          end
        end

        def stop(spinner)
          return unless spinner
          spinner.kill.join
          print "\r\e[2K"
        end
      end
    end
  end
end
