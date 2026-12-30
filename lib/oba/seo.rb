module Oba
  # robots.txt, sitemap.xml and the web manifest. A file with the same name in public/ wins,
  # because Static runs before the router.
  module SEO
    class << self
      def answer(router, request)
        return unless request.get? || request.head?
        case request.path_info
        when "/robots.txt" then text(robots, "text/plain; charset=utf-8")
        when "/sitemap.xml" then text(sitemap(router), "application/xml")
        when "/up" then [200, { "content-type" => "text/plain", "cache-control" => "no-store" }, ["ok"]]
        end
      end

      def robots = "User-agent: *\nAllow: /\n\nSitemap: #{Oba.url("/sitemap.xml")}\n"

      def public_pages(router)
        router.routes.select { it.component && it.access.keys == [:public] && it.handler.search }
      end

      def sitemap(router)
        entries = public_pages(router).reject { it.pattern.include?(":") }.map { [it.pattern, nil] }
        if File.exist?(Oba.app!.path("web/sitemap.rb"))
          list = RouteFile.load("web/sitemap.rb", Sitemap).new
          list.load
          entries += list.entries
        end
        urls = entries.uniq(&:first).first(50_000).map do |path, updated_at|
          "<url><loc>#{escape(Oba.url(path))}</loc>#{"<lastmod>#{updated_at.to_time.utc.iso8601}</lastmod>" if updated_at}</url>"
        end
        %(<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n#{urls.join("\n")}\n</urlset>\n)
      end

      private

      def text(body, type) = [200, { "content-type" => type, "cache-control" => "public, max-age=3600" }, [body]]
      def escape(text) = Rack::Utils.escape_html(text)
    end
  end

  # Adds pages with dynamic URLs to the sitemap, from web/sitemap.rb.
  class Sitemap
    attr_reader :entries

    def self.load(&block) = define_method(:load, &block)

    def initialize = @entries = []
    def load = nil

    private

    def add(path, updated_at: nil) = @entries << [path, updated_at]
  end
end
