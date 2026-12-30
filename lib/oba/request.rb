require "ipaddr"

module Oba
  # A Rack request with the parts oba needs: JSON bodies, uploads, the real client address and the user.
  class Request < Rack::Request
    def inertia? = env["HTTP_X_INERTIA"] == "true"
    def api? = path_info == "/api" || path_info.start_with?("/api/")
    def json? = media_type == "application/json"
    def wants_json? = api? || (env["HTTP_ACCEPT"].to_s.include?("application/json") && !inertia?)
    def id = env["oba.request_id"]
    def session = env["rack.session"] ||= {}

    # HTML forms can only send GET and POST, so oba's Form posts to /notes/5?_method=delete.
    def request_method
      return super unless env["REQUEST_METHOD"] == "POST" && !api?
      wanted = query_input["_method"].to_s.upcase
      %w[PUT PATCH DELETE].include?(wanted) ? wanted : "POST"
    end

    # The visitor's address. X-Forwarded-For is only believed when it comes from a trusted proxy,
    # because anyone can send that header.
    def client_ip
      @client_ip ||= begin
        chain = env["HTTP_X_FORWARDED_FOR"].to_s.split(",").map(&:strip)
        address = env["REMOTE_ADDR"].to_s
        address = chain.pop while chain.any? && trusted_proxy?(address)
        address
      end
    end

    def trusted_proxy?(address)
      Oba.app!.trusted_proxies.any? { it.include?(address) }
    rescue IPAddr::InvalidAddressError
      false
    end

    # The body as a hash. Raises 400 if it can't be read.
    def input
      @input ||= json? ? parse_json : parse_form
    end

    def query_input
      @query_input ||= Rack::Utils.parse_nested_query(query_string)
    rescue Rack::BadRequest
      raise HTTPError.new(400)
    end

    # Checks the size before the body is read. Puma has already saved large bodies to a temporary file.
    def check_size!(limit = nil)
      limit ||= env.fetch("oba.max_body", 1024 * 1024)
      size = env["CONTENT_LENGTH"].to_i
      size = body.size if size.zero? && body.respond_to?(:size)
      raise HTTPError.new(413) if size > limit
    end

    # The user and their login, read once per request.
    def login_session
      return @login_session if defined?(@login_session)
      @login_session = Auth.find_session(self)
    end

    def user
      return @user if defined?(@user)
      @user = api? ? Auth.api_user(self) : login_session && ::User.find_by(id: login_session[:user_id])
    end

    def forget_user
      remove_instance_variable(:@user) if defined?(@user)
      remove_instance_variable(:@login_session) if defined?(@login_session)
    end

    # The page that sent the form, if it is on this site.
    def back_path
      from = URI.parse(referer.to_s)
      return nil unless from.is_a?(URI::HTTP) && from.host == host && from.port == port
      path = from.path.empty? ? "/" : from.path
      return nil if path.start_with?("//")
      from.query ? "#{path}?#{from.query}" : path
    rescue URI::InvalidURIError
      nil
    end

    private

    def parse_json
      text = body&.read.to_s
      return {} if text.empty?
      data = ::JSON.parse(text, max_nesting: 20)
      raise HTTPError.new(400) unless data.is_a?(Hash)
      data
    rescue ::JSON::ParserError, ::JSON::NestingError, EncodingError
      raise HTTPError.new(400)
    end

    def parse_form
      return {} if body.nil?
      uploads(self.POST)
    rescue Rack::BadRequest
      raise HTTPError.new(400)
    end

    def uploads(value)
      case value
      when Hash
        return Upload.new(tempfile: value[:tempfile], name: value[:filename]) if value[:tempfile]
        value.transform_values { uploads(it) }
      when Array then value.map { uploads(it) }
      else value
      end
    end
  end
end
