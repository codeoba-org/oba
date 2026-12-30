require "net/http"

module Oba
  # Asks Node, or Vite in development, to turn Svelte into HTML. Node only listens on this computer.
  module SSR
    class << self
      def available? = !url.nil?

      # Returns { head:, body: } of a page, or nil if the browser should render the page itself.
      def render(page)
        return nil unless Oba.app!.ssr? && available?
        started = now
        data = ask(HTML.json(page), seconds: 3)
        Trace.current&.ssr_ms = ((now - started) * 1000).round(1)
        { head: Array(data["head"]).join("\n"), body: data["body"] }
      rescue => e
        raise if Oba.test?
        Oba.log.error("ssr failed", page: page[:component], error: e.message)
        Trace.current&.ssr_error = e.message
        nil
      end

      # Returns { "head" =>, "body" => } of an email. A browser can't help here, so a failure is an error.
      def mail(data)
        raise SetupError.new("Emails need Node", hint: "`oba dev` and `oba start` run it for you.") unless available?
        ask(::JSON.generate(data), seconds: 10)
      end

      private

      def url = ENV["OBA_SSR_URL"] || (Assets.vite && "#{Assets.vite}/__oba_ssr")

      def ask(body, seconds:)
        uri = URI(url)
        response = Net::HTTP.start(uri.host, uri.port, open_timeout: 1, read_timeout: seconds) do |http|
          http.post(uri.path.empty? ? "/" : uri.path, body, "content-type" => "application/json")
        end
        data = ::JSON.parse(response.body)
        raise "#{data["error"]}\n#{data["stack"]}" unless response.is_a?(Net::HTTPSuccess)
        data
      end

      def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
