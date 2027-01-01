ENV["OBA_ENV"] = "test"
require "minitest"
require "rack/test"

module Oba
  # A base class for the app's tests. Each test runs in a transaction that is undone at the end.
  #
  #   class NotesTest < Oba::Test
  #     def test_notes_need_a_login
  #       get "/notes"
  #       assert_redirect "/login"
  #     end
  #   end
  class Test < Minitest::Test
    attr_reader :response

    def run
      result = nil
      Oba.app!.boot
      return super unless Oba.app!.db?
      # Not joinable, so a transaction inside the test is a real one that can be undone by itself.
      ActiveRecord::Base.transaction(joinable: false, requires_new: true) do
        result = super
        raise ActiveRecord::Rollback
      end
      result
    end

    def before_setup
      super
      Mail.deliveries.clear
      AI::Fake.clear
      clear_redis if Oba.settings.redis_url
      @browser = Rack::Test::Session.new(Oba.app!, URI(Oba.site.url).host)
      @headers = {}
    end

    # --- requests ---

    # Opens a page the way a click on a link does. `props` then holds what the page received.
    def get(path, query = {}) = send_request(:get, path, query, inertia: !path.start_with?("/api"))

    # Opens a page the way a first visit does, and returns the HTML.
    def visit(path) = send_request(:get, path, {}, inertia: false).body

    %i[post put patch delete].each do |verb|
      define_method(verb) do |path, input = {}|
        if input.values.any? { it.is_a?(Rack::Test::UploadedFile) }
          send_request(verb, path, input, inertia: true)
        else
          send_request(verb, path, ::JSON.generate(input), inertia: !path.start_with?("/api"), type: "application/json")
        end
      end
    end

    # Calls a tool of an MCP server the way an AI does, and returns the text that the AI gets.
    #   assert_includes call_tool("/api/mcp", "list_notes", limit: 5), "Buy milk"
    def call_tool(path, name, **input)
      message = { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name:, arguments: input } }
      send_request(:post, path, ::JSON.generate(message), inertia: false, type: "application/json", accept: "application/json, text/event-stream")
      return unless response.ok?
      flunk("The MCP server answered: #{json.dig(:error, :message)}") if json[:error]
      json[:result][:content].map { it[:text] }.join("\n")
    end

    def follow_redirect = get(response["location"])
    def upload(file, type = "application/octet-stream") = Rack::Test::UploadedFile.new(file, type)

    # --- users ---

    def create_user(email: "user#{SecureRandom.hex(4)}@example.com", password: nil, **values)
      User.create!({ email:, verified_at: Time.now, password_hash: password && Auth.hash_password(password) }.merge(values))
    end

    def login(user)
      token = SecureRandom.hex(16)
      Database::Session.create!(token_hash: Digest::SHA256.hexdigest(token), user_id: user.id, confirmed_at: Time.now, expires_at: Time.now + 3600)
      @headers["oba.test_login"] = token
      user
    end

    def logout = @headers.delete("oba.test_login")
    def use_api_token(user) = use_token(Auth.create_api_token(user, name: "test"))
    def use_token(token) = @headers["HTTP_AUTHORIZATION"] = "Bearer #{token}"

    # The next answers of the AI, in order. Tests never call a real one.
    #   ai_answers "Hello", { title: "Typed data" }
    def ai_answers(*answers) = AI::Fake.answers.concat(answers)

    # --- results ---

    def json = ::JSON.parse(response.body, symbolize_names: true)
    def props = json.fetch(:props) { flunk("The answer is not a page. Status: #{response.status}") }
    def flash = json[:flash] || {}
    def emails = Mail.deliveries
    def jobs = Database::QueuedJob.order(:id).map { [Object.const_get(it[:job]), *::JSON.parse(it[:args])] }
    def run_jobs = Jobs.run_all

    def assert_status(status) = assert_equal(status, response.status, "Wrong status. The answer was: #{response.body[0, 300]}")

    def assert_redirect(path)
      assert_includes [301, 302, 303], response.status, "Expected a redirect to #{path}, but the status is #{response.status}."
      assert_equal path, response["location"]
    end

    # The last form was refused because of this field.
    def assert_invalid(field, message = nil)
      errors = response.status == 422 ? json[:fields] : (follow_redirect && props[:errors])
      assert errors&.key?(field), "Expected an error for #{field}, but got #{errors.inspect}."
      assert_match message, errors[field] if message
    end

    private

    # Redis isn't undone by the transaction around a test.
    def clear_redis = Redis.client.then { |redis| redis.scan_each(match: "oba:*") { redis.del(it) } }

    def send_request(verb, path, input, inertia:, type: nil, accept: nil)
      headers = @headers.dup
      headers.merge!("HTTP_X_INERTIA" => "true", "HTTP_X_INERTIA_VERSION" => Assets.version) if inertia
      headers["CONTENT_TYPE"] = type if type
      headers["HTTP_ACCEPT"] = accept if accept
      headers["HTTP_REFERER"] = @last_page if @last_page
      @browser.public_send(verb, path, input, headers)
      @response = @browser.last_response
      @last_page = @browser.last_request.url if verb == :get && @response.ok?
      @response
    end

  end
end
