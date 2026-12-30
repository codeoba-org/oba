require "mail"
require "cgi"

module Oba
  # Emails are Svelte files. This sends mail/welcome.svelte, which gets `name` as a prop:
  #   send_mail "welcome", to: user.email, subject: "Welcome", name: user.name
  module Mail
    # One email, ready to be sent. In tests, `emails` is a list of these.
    Message = Struct.new(:template, :to, :subject, :from, :reply_to, :props, :html, :text, keyword_init: true)

    @deliveries = []

    class << self
      attr_reader :deliveries # filled in tests

      # Everything besides the named options becomes a prop. `text:` alone sends plain text without a Svelte file.
      def deliver(template = nil, to:, subject:, from: nil, reply_to: nil, text: nil, **props)
        raise ArgumentError, "the email #{template.inspect} has no recipient" if to.to_s.strip.empty?
        raise ArgumentError, "an email needs the name of a Svelte file, or `text:`" unless template || text
        from ||= Oba.settings.mail_from || "#{Oba.site.name} <hello@#{URI(Oba.site.url).host}>"
        message = Message.new(template:, to:, subject:, from:, reply_to:, props: simple(props, template), text:)
        draw(message) if template
        hand_over(message)
        Trace.current&.emails&.push({ to:, subject: })
        nil
      end

      # Emails kept by development instead of being sent, newest first.
      def saved = Dir[File.join(folder, "*.json")].sort.reverse.first(50).map { ::JSON.parse(File.read(it)) }
      def folder = Oba.app!.path("tmp/mail")

      private

      # Svelte gets only plain values, so that a record can't carry its other columns into an email.
      def simple(value, path)
        case value
        when Hash then value.to_h { |key, item| [key.to_sym, simple(item, "#{path}.#{key}")] }
        when Array then value.map { simple(it, path) }
        when String, Integer, Float, true, false, nil then value
        when Symbol then value.to_s
        when Time, DateTime then value.to_time.utc.iso8601(3)
        when Date then value.iso8601
        else raise ArgumentError, "#{path} is a #{value.class}. Give the email text, numbers, times, lists and hashes, such as `name: user.name`."
        end
      end

      def draw(message)
        file = "mail/#{message.template}.svelte"
        raise SetupError.new("The email #{message.template} has no Svelte file", hint: "Create #{file}.") unless File.exist?(Oba.app!.path(file))
        # Most tests run without Node and look at the props. `oba test --ssr` draws the emails too.
        return if Oba.test? && !SSR.available?
        parts = SSR.mail({ mail: message.template, props: message.props, locale: I18n.locale, site: Oba.site.to_h.slice(:name, :description, :url) })
        message.html = <<~HTML
          <!doctype html>
          <html lang="#{I18n.locale}">
          <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width">
          <title>#{Rack::Utils.escape_html(message.subject)}</title>
          #{parts["head"]}
          </head>
          <body>#{parts["body"]}</body>
          </html>
        HTML
        message.text ||= plain(parts["body"])
      end

      def hand_over(message)
        if Oba.test? then deliveries << message
        elsif Oba.settings.smtp_url then send_with_smtp(build(message))
        elsif Oba.development? then save(message)
        else raise SetupError.new("Email can't be sent", hint: "Set SMTP_URL, such as smtp://user:password@smtp.example.com:587")
        end
      end

      # Some people read emails as plain text, and spam filters look for it.
      def plain(html)
        text = html.gsub(/\s+/, " ").gsub(/<a [^>]*href="([^"]+)"[^>]*>(.*?)<\/a>/, '\2: \1').gsub(%r{</(p|h\d|div|li|tr)>|<br ?/?>}, "\n").gsub(/<[^>]+>/, "")
        CGI.unescapeHTML(text).gsub(/^[ \t]+/, "").gsub(/\n{3,}/, "\n\n").strip
      end

      # The mail gem encodes header values, and line breaks are removed, so a subject can't add headers.
      def build(message)
        ::Mail.new(charset: "UTF-8") do
          from message.from
          to message.to
          reply_to message.reply_to if message.reply_to
          subject message.subject.to_s.tr("\r\n", "  ")
          if message.html
            text_part { content_type("text/plain; charset=UTF-8"); body(message.text) }
            html_part { content_type("text/html; charset=UTF-8"); body(message.html) }
          else
            body message.text
          end
        end
      end

      def send_with_smtp(mail)
        server = URI(Oba.settings.smtp_url)
        mail.delivery_method :smtp, address: server.host, port: server.port || (server.scheme == "smtps" ? 465 : 587),
          user_name: server.user && CGI.unescape(server.user), password: server.password && CGI.unescape(server.password),
          ssl: server.scheme == "smtps", enable_starttls_auto: true, open_timeout: 10, read_timeout: 20
        mail.deliver!
      end

      def save(message)
        FileUtils.mkdir_p(folder)
        id = "#{Time.now.strftime("%Y%m%d%H%M%S%L")}-#{SecureRandom.hex(3)}"
        File.write(File.join(folder, "#{id}.json"), ::JSON.generate({ id:, **message.to_h.except(:props), sent_at: Time.now.iso8601 }))
        Oba.log.info("email", to: message.to, subject: message.subject, open: Oba.url("/_oba/mail/#{id}"))
      end
    end
  end
end
