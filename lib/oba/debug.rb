module Oba
  # The development pages under /_oba: recent requests, API calls, sent emails and the launch list.
  # This class is never loaded in production.
  class Debug
    KEEP = 100
    @traces = []
    @lock = Mutex.new

    class << self
      def remember(trace) = @lock.synchronize { @traces.unshift(trace).slice!(KEEP..) }
      def traces = @lock.synchronize { @traces.dup }
      def find(id) = traces.find { it.id == id }
    end

    def initialize(app) = @app = app

    def call(env)
      path = env["PATH_INFO"]
      return @app.call(env) unless path == "/_oba" || path.start_with?("/_oba/")
      request = Request.new(env)
      raise HTTPError.new(403, "The debug page only opens on your own computer: http://localhost:#{request.port}/_oba") unless local?(request)
      case path.delete_prefix("/_oba")
      when "", "/" then page("debug", traces: self.class.traces, launch: Check.new(Oba.app!).launch)
      when %r{\A/requests/(\h+)\z} then (trace = self.class.find($1)) ? page("request", trace:) : missing
      when "/api" then page("debug_api", routes: DebugAPI.new.routes)
      when "/api/call" then call_api(request)
      when "/mail" then page("mails", mails: Mail.saved)
      when %r{\A/mail/([\w-]+)\z} then (mail = Mail.saved.find { it["id"] == $1 }) ? page("mail", mail:) : missing
      when %r{\A/mail/([\w-]+)/html\z}
        mail = Mail.saved.find { it["id"] == $1 }
        mail ? html(mail["html"].to_s, "x-frame-options" => "SAMEORIGIN", "content-security-policy" => "sandbox allow-popups allow-top-navigation-by-user-activation; img-src *; style-src 'unsafe-inline'") : missing
      else missing
      end
    end

    private

    # These pages show login links and can act as any user. A tunnel such as ngrok, or a website that
    # pretends to be localhost, must not reach them.
    def local?(request)
      %w[localhost 127.0.0.1 [::1]].include?(request.env["HTTP_HOST"].to_s.sub(/:\d+\z/, "")) && !request.env.key?("HTTP_X_FORWARDED_FOR")
    end

    def call_api(request)
      api = DebugAPI.new
      route = api.find(request.query_input["method"], request.query_input["url"]) or missing
      sent = request.request_method == "POST"
      form = sent ? request.input : api.example(route)
      answer = api.call(route, form, from: request.client_ip) if sent
      problem, result = answer.is_a?(String) ? [answer, nil] : [nil, answer]
      page("debug_call", route:, form:, problem:, result:, names: api.names_in(route), emails: api.emails, body: api.body?(route))
    end

    def page(name, **locals)
      html(View.render(name, layout: "debug_layout", **locals), "content-security-policy" => "default-src 'self'; style-src 'unsafe-inline'")
    end

    def html(text, headers = {}) = [200, { "content-type" => "text/html; charset=utf-8" }.merge(headers), [text]]
    def missing = raise(HTTPError.new(404))
  end
end
