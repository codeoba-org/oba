module Oba
  # The server side of the Inertia protocol, version 3: https://inertiajs.com/the-protocol
  # The browser asks for HTML once, and then for JSON pages while the visitor clicks around.
  module Inertia
    class << self
      def page(request, component, props, status: 200, shared: true)
        if request.inertia? && request.get? && status == 200 && request.env["HTTP_X_INERTIA_VERSION"].to_s != Assets.version
          # The browser runs an older frontend. It loads the page again. Flash messages stay for then.
          return [409, { "x-inertia-location" => absolute(request, request.fullpath), "x-inertia-version" => Assets.version }, []]
        end
        data = page_object(request, component, props, shared)
        Trace.current&.props = data[:props]
        headers = { "vary" => "X-Inertia" }
        if request.inertia?
          return [status, headers.merge("content-type" => "application/json", "x-inertia" => "true"), [::JSON.generate(data)]]
        end
        [status, headers.merge("content-type" => "text/html; charset=utf-8"), [HTML.document(data)]]
      end

      # Redirects need a special answer when the browser's Inertia client can't follow them itself.
      def redirect(request, to, away: false)
        return [303, { "location" => to }, []] unless request.inertia?
        return [409, { "x-inertia-location" => to }, []] if away
        return [409, { "x-inertia-redirect" => absolute(request, to) }, []] if to.include?("#")
        [303, { "location" => to }, []]
      end

      private

      def absolute(request, path) = "#{Oba.production? ? Oba.site.url : request.base_url}#{path}"

      def page_object(request, component, props, shared)
        session = request.session
        props = props.merge(shared: shared ? Shared.for(request) : nil, locale: I18n.locale.to_s, site: { name: Oba.site.name, description: Oba.site.description, url: Oba.site.url })
        props = partial(request, component, props)
        props[:errors] = session.delete("errors") || {}
        page = { component:, props:, url: request.fullpath, version: Assets.version }
        flash = session.delete("flash")
        page[:flash] = flash if flash&.any?
        page
      end

      # A partial reload asks for some of the props of the page that is already open.
      def partial(request, component, props)
        return props unless request.env["HTTP_X_INERTIA_PARTIAL_COMPONENT"] == component
        only = request.env["HTTP_X_INERTIA_PARTIAL_DATA"].to_s.split(",").map { it.strip.split(".").first.to_sym }
        except = request.env["HTTP_X_INERTIA_PARTIAL_EXCEPT"].to_s.split(",").map { it.strip.to_sym }
        props = props.slice(*only) if only.any?
        props.except(*except)
      end
    end
  end

  # The HTML around a page.
  module HTML
    class << self
      def document(page)
        rendered = SSR.render(page)
        head = rendered ? rendered[:head] : "<title>#{escape(Oba.site.name)}</title>"
        body = rendered ? rendered[:body] : %(<script data-page="app" type="application/json">#{json(page)}</script><div id="app"></div>)
        <<~HTML
          <!doctype html>
          <html lang="#{I18n.locale}">
          <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1">
          <link rel="icon" href="/favicon.ico" sizes="32x32">
          <link rel="icon" href="/icon.svg" type="image/svg+xml">
          <link rel="apple-touch-icon" href="/apple-touch-icon.png">
          <link rel="manifest" href="/site.webmanifest">
          #{Assets.tags(page[:component])}
          #{head}
          </head>
          <body>
          #{body}
          </body>
          </html>
        HTML
      end

      # JSON that is safe inside a <script> element: "<" can't close it.
      def json(data) = ::JSON.generate(data).gsub("<", "\\u003C").gsub("\u2028", "\\u2028").gsub("\u2029", "\\u2029")
      def escape(text) = Rack::Utils.escape_html(text.to_s)
    end
  end

  # The built JS and CSS, or Vite's development server.
  module Assets
    class << self
      def vite = ENV["OBA_VITE_URL"]
      def reset! = @manifest = @version = nil

      def version
        return "dev" if vite
        @version ||= File.exist?(manifest_path) ? Digest::MD5.file(manifest_path).hexdigest : "none"
      end

      def tags(component)
        if vite
          return %(<script type="module" src="#{vite}/@vite/client"></script>\n<script type="module" src="#{vite}/.oba/client/client.ts"></script>)
        end
        return "<!-- The frontend isn't built. Run: oba build -->" unless manifest
        files = manifest
        entry = files.fetch(".oba/client/client.ts")
        chunks = [entry]
        page_file = "web/#{component == "/" ? "" : "#{component}/"}page.svelte"
        page_file = "web/error.svelte" if component == "error"
        chunks += [files[page_file], *layouts(page_file).map { files[it] }].compact
        all = chunks.flat_map { with_imports(it) }.uniq
        css = all.flat_map { it["css"] || [] }.uniq.map { %(<link rel="stylesheet" href="/build/#{it}">) }
        preload = (all - [entry]).map { %(<link rel="modulepreload" href="/build/#{it["file"]}">) }
        [*css, *preload, %(<script type="module" src="/build/#{entry["file"]}"></script>)].join("\n")
      end

      private

      def manifest_path = Oba.app!.path("public/build/.vite/manifest.json")
      def manifest = @manifest ||= (::JSON.parse(File.read(manifest_path)) if File.exist?(manifest_path))

      def layouts(page_file)
        parts = File.dirname(page_file).split("/")
        parts.each_index.map { |i| (parts[0..i] + ["layout.svelte"]).join("/") }
      end

      def with_imports(chunk, seen = {})
        return [] if seen[chunk["file"]]
        seen[chunk["file"]] = true
        [chunk, *(chunk["imports"] || []).flat_map { with_imports(manifest.fetch(it), seen) }]
      end
    end
  end
end
