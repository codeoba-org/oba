module Oba
  # Structured logs: one JSON object per line in production, short readable lines in development.
  class Log
    LEVELS = %w[debug info warn error].freeze

    def initialize(out: $stdout) = (@out, @lock = out, Mutex.new)

    def info(message, **data) = write("info", message, data)
    def warn(message, **data) = write("warn", message, data)
    def error(message, **data) = write("error", message, data)

    def exception(error, **data)
      return error("#{error.class}: #{error.message}", backtrace: Array(error.backtrace).first(20), **data) if Oba.production?
      return if Oba.test?
      frames = self.class.app_frames(error).first(5).map { "#{it[:file]}:#{it[:line]}" }
      write("error", "#{error.class}: #{error.message.lines.first&.chomp}", { at: frames.first })
      frames.drop(1).each { |frame| puts_line("            #{frame}") }
    end

    def request(trace)
      if Oba.production?
        write("info", "request", { method: trace.method, path: trace.path, status: trace.status, ms: trace.ms, queries: trace.queries.size, request_id: trace.id })
      elsif Oba.development?
        puts_line(CLI::UI.request_line(trace))
      end
    end

    # The parts of a backtrace that are in the app, with the first one showing its code.
    def self.app_frames(error)
      root = Oba.app!.root
      error.backtrace_locations.to_a.filter_map do |place|
        path = place.path.to_s # files in web/ have no absolute_path
        next unless path.start_with?("#{root}/") && !path.include?("/node_modules/") && !path.include?("/vendor/")
        { file: path.delete_prefix("#{root}/"), line: place.lineno, code: code_around(path, place.lineno) }
      end
    end

    def self.code_around(path, line)
      lines = File.readlines(path, chomp: true)
      first = [line - 4, 0].max
      lines[first, 7].each_with_index.map { |text, i| [first + i + 1, text] }
    end

    private

    def write(level, message, data)
      return if Oba.test?
      if Oba.production?
        puts_line(::JSON.generate({ time: Time.now.utc.iso8601(3), level:, message: }.merge(data.compact)))
      else
        puts_line(CLI::UI.log_line(level, message, data.compact))
      end
    end

    def puts_line(text) = @lock.synchronize { @out.puts(text); @out.flush }
  end

  # What happened during one request. The debug page shows these; production only logs a summary.
  class Trace
    SECRET = /pass|token|secret|key|cookie|authorization/i

    attr_reader :id, :method, :path, :started_at, :queries, :emails
    attr_accessor :status, :ms, :props, :ssr_ms, :ssr_error, :error, :route

    def self.current = Thread.current[:oba_trace]

    def self.record(env)
      trace = Thread.current[:oba_trace] = new(env)
      from = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      response = yield
      trace.status = response[0]
      response
    ensure
      if trace
        trace.ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - from) * 1000).round(1)
        trace.status ||= 500
        trace.route = env["oba.route"]&.file
        trace.hide_secrets(env["oba.params"])
        Oba.log.request(trace)
        Debug.remember(trace) if Oba.development?
      end
      Thread.current[:oba_trace] = nil
    end

    def initialize(env)
      @id = env["oba.request_id"]
      @method = env["REQUEST_METHOD"]
      @path = env["PATH_INFO"]
      @started_at = Time.now
      @queries = []
      @emails = []
    end

    def query(sql, values, ms)
      # Values are hidden when the query touches something secret.
      secret = sql.match?(SECRET)
      sql = sql.gsub(/'(?:[^']|'')*'/, "'[hidden]'") if secret
      sql += "\n#{secret ? "[hidden]" : values.inspect}" if values&.any?
      @queries << { sql:, ms: }
    end

    # Links from emails have a token in the URL. It must not end up in a log.
    def hide_secrets(params)
      params&.each { |name, value| @path = @path.sub(value, "[hidden]") if name.match?(SECRET) }
    end

    # Props with anything secret replaced.
    def self.clean(value)
      case value
      when Hash then value.to_h { |k, v| [k, k.to_s.match?(SECRET) ? "[hidden]" : clean(v)] }
      when Array then value.map { clean(it) }
      else value
      end
    end
  end
end
