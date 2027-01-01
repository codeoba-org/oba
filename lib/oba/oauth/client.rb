require "net/http"
require "ipaddr"
require "timeout"

module Oba
  module OAuth
    # A program that wants to connect. Nobody has to add it first. It says who it is in one of two ways:
    #   - Its ID is an https address with a small JSON file about it. `host` is then its proven home.
    #   - It registers at /api/oauth/register. Its ID holds its name and addresses, signed, so nothing is stored.
    # Anyone can do both, so the name alone proves nothing. The user decides on the consent page.
    Client = Struct.new(:id, :name, :redirect_uris, :host, keyword_init: true) do
      # Programs on the user's computer take any free port, so there the port may differ.
      def redirects_to?(address)
        redirect_uris.include?(address) || (Client.local?(address) && redirect_uris.any? { Client.local?(it) && Client.without_port(it) == Client.without_port(address) })
      end
    end

    class Client
      MAX_BYTES = 1000 # the ID becomes part of an address, and waits in a cookie during the login
      MAX_DOCUMENT = 10 * 1024
      LOCAL = %w[localhost 127.0.0.1 [::1]].freeze
      # A browser would run or show these itself. Others, such as cursor://, open a program.
      NEVER = %w[javascript data vbscript file blob about ftp ws wss view-source].freeze
      # Addresses inside a network. A program's ID must not make this server read them.
      PRIVATE = %w[0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.0.0.0/24 192.168.0.0/16 198.18.0.0/15
        224.0.0.0/4 240.0.0.0/4 ::/127 64:ff9b::/96 64:ff9b:1::/48 2002::/16 fc00::/7 fe80::/10 fec0::/10 ff00::/8].map { IPAddr.new(it) }.freeze

      class << self
        # Raises Problem if the program is unknown.
        def find(id, user)
          return registered(id) unless id.to_s.start_with?("https://")
          data = Oba.cache.get(key(id)) || read_document(id, user).tap { Oba.cache.set(key(id), it, expires_in: 600) }
          new(id:, name: data["name"], redirect_uris: data["redirect_uris"], host: URI(id).host)
        end

        # The answer to a program that registers.
        def register(input)
          data = { "name" => clean_name(input["client_name"]) || "A program", "redirect_uris" => clean_addresses(input["redirect_uris"]) }
          text = ::JSON.generate(data)
          raise Problem.new("invalid_client_metadata", "The name and the addresses are too long.") if text.bytesize > MAX_BYTES
          { client_id: "#{Base64.urlsafe_encode64(text, padding: false)}.#{Oba.sign(text, purpose: "oauth client")}", client_name: data["name"],
            redirect_uris: data["redirect_uris"], grant_types: %w[authorization_code refresh_token], response_types: ["code"], token_endpoint_auth_method: "none" }
        end

        def local?(address) = (uri = parse(address)) && uri.scheme == "http" && LOCAL.include?(uri.host)
        def without_port(address) = parse(address).then { [it.host, it.path, it.query] }

        def parse(address)
          URI.parse(address)
        rescue URI::InvalidURIError
          nil
        end

        private

        def key(id) = "oauth client #{Digest::SHA256.hexdigest(id)}"
        def unknown!(message = I18n.t("oba.oauth.unknown")) = raise(Problem.new("invalid_client", message))

        def registered(id)
          encoded, signature = id.to_s.split(".", 2)
          text = Base64.urlsafe_decode64(encoded.to_s)
          unknown! unless Oba.signed?(text, signature, purpose: "oauth client")
          data = ::JSON.parse(text)
          new(id:, name: data["name"], redirect_uris: data["redirect_uris"])
        rescue ArgumentError
          unknown!
        end

        def clean_name(name) = name.is_a?(String) && name.scrub("").gsub(/[[:cntrl:]\p{Cf}]/, "").strip[0, 60].presence

        def clean_addresses(list)
          good = list.is_a?(Array) && list.size.between?(1, 20) && list.all? { it.is_a?(String) && address?(it) }
          raise Problem.new("invalid_redirect_uri", "Use https, http on localhost, or the address of an app such as cursor://callback.") unless good
          list
        end

        def address?(address)
          uri = parse(address) or return false
          return false if uri.fragment || uri.userinfo
          case uri.scheme
          when "https" then uri.host.present?
          when "http" then LOCAL.include?(uri.host)
          when nil, *NEVER then false
          else uri.host.present? || uri.path.present?
          end
        end

        # --- programs with a file about them ---

        def read_document(id, user)
          uri = parse(id)
          unknown! unless uri.is_a?(URI::HTTPS) && uri.host.present? && uri.path.length > 1 && !uri.fragment && !uri.userinfo && id.length <= 300
          too_many = RateLimit.hit("oauth client user #{user.id}", 30, 300) unless Oba.test? && !RateLimit.on_in_tests
          raise HTTPError.new(429, headers: { "retry-after" => too_many.to_s }) if too_many
          data = ::JSON.parse(download(uri))
          # The file must name its own address, or a program could pretend to be another one.
          unknown! unless data.is_a?(Hash) && data["client_id"] == id
          { "name" => clean_name(data["client_name"]) || uri.host, "redirect_uris" => clean_addresses(data["redirect_uris"]) }
        rescue ::JSON::ParserError, EncodingError, SocketError, SystemCallError, IOError, Timeout::Error, OpenSSL::SSL::SSLError, Net::ProtocolError, Net::HTTPBadResponse => e
          Oba.log.warn("The file about an OAuth program can't be read", address: id, error: e.class.name)
          unknown!("The file about this program can't be read: #{uri.host}")
        end

        # Connects to exactly the address that was checked, follows no redirects and uses no proxy.
        def download(uri)
          Timeout.timeout(10) do
            http = Net::HTTP.new(uri.host, uri.port, nil)
            http.ipaddr = public_address(uri)
            http.use_ssl = true
            http.open_timeout = http.read_timeout = 5
            text = +""
            http.start do
              http.request(Net::HTTP::Get.new(uri, "accept" => "application/json", "accept-encoding" => "identity")) do |response|
                unknown!("The file about this program can't be read: #{uri.host}") unless response.code == "200"
                response.read_body do |piece|
                  text << piece
                  unknown!("The file about this program is too long: #{uri.host}") if text.bytesize > MAX_DOCUMENT
                end
              end
            end
            text.force_encoding(Encoding::UTF_8)
          end
        end

        def public_address(uri)
          addresses = Addrinfo.getaddrinfo(uri.hostname, uri.port, nil, :STREAM).map(&:ip_address)
          unknown!("The file about this program can't be read: #{uri.host}") if addresses.empty? || addresses.any? { inside?(it) }
          addresses.first
        end

        def inside?(address)
          ip = IPAddr.new(address.sub(/%.*/, "")).native
          PRIVATE.any? { it.include?(ip) }
        end
      end
    end
  end
end
