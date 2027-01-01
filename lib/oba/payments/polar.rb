require "net/http"

module Oba
  module Payments
    # Polar's checkout and customer portal. Polar sells in its own name, so it also collects and pays the sales tax.
    # It has no prices of its own in app.rb: a price there is a product ID. Needs no gem.
    class Polar
      SERVERS = { "sandbox" => "https://sandbox-api.polar.sh", "production" => "https://api.polar.sh" }.freeze
      VERSION = "2026-10"
      # Named one by one, because Polar doesn't promise to list the ended ones otherwise.
      STATUSES = %w[incomplete incomplete_expired trialing active past_due canceled unpaid paused trial_ended].freeze
      PROBLEMS = %w[order.refunded dispute.created].freeze
      MAX_AGE = 5 * 60

      class Failed < StandardError; end

      def initialize(server: nil, token: nil, webhook_secret: nil)
        @server = server
        @token = token
        @webhook_secret = webhook_secret
      end

      def name = "polar"

      # Polar allows one customer per email, so there may be one from before, such as from a deleted account.
      def create_customer(user)
        find_customer(user) || call("POST", "/v1/customers/", { email: user.email })["id"]
      end

      # The product decides whether it is a subscription.
      def checkout_url(customer:, price:, subscription:, success:, cancel:, **options) # rubocop:disable Lint/UnusedMethodArgument
        call("POST", "/v1/checkouts/", { products: [price], customer_id: customer, success_url: success, return_url: cancel, **options })["url"]
      end

      def portal_url(customer:, back:) = call("POST", "/v1/customer-sessions/", { customer_id: customer, return_url: back })["customer_portal_url"]

      def subscriptions(customer)
        query = URI.encode_www_form(customer_id: customer, limit: 100, status: STATUSES)
        call("GET", "/v1/subscriptions/?#{query}")["items"].map do |sub|
          Subscription.new(id: sub["id"], price: sub["product_id"], status: sub["status"], renews_at: time(sub["current_period_end"]),
            ends_at: time(sub["ends_at"]))
        end
      end

      # 403 means that it has already ended.
      def cancel(id) = call("DELETE", "/v1/subscriptions/#{id}", accept: ["AlreadyCanceledSubscription"])

      def event(request)
        body = request.body.read
        check_signature!(request.env, body)
        event = ::JSON.parse(body)
        kind = kind_of_event(event) or return
        data = event["data"]
        payment = Payment.new(id: data["id"], amount: data["total_amount"], currency: data["currency"], metadata: data["metadata"].to_h, raw: data) if kind == :paid
        Event.new(id: request.env["HTTP_WEBHOOK_ID"], type: event["type"], customer: data["customer_id"] || data.dig("customer", "id"), kind:, payment:, raw: event)
      rescue ::JSON::ParserError
        raise HTTPError.new(400, "The message is not JSON")
      end

      private

      def kind_of_event(event)
        type = event["type"].to_s
        return :problem if PROBLEMS.include?(type)
        return :subscription if type.start_with?("subscription.")
        return unless type == "order.paid"
        event["data"]["billing_reason"] == "purchase" ? :paid : :subscription # the first payment and each renewal
      end

      # An unverified email may belong to somebody else, who must not lose their customer page to this user.
      def find_customer(user)
        found = call("GET", "/v1/customers/?#{URI.encode_www_form(email: user.email)}")["items"].first or return
        return found["id"] if user.verified_at
        raise HTTPError.new(422, "Please verify your email first")
      end

      # The scheme of standardwebhooks.com: an HMAC of the ID, the time and the body.
      def check_signature!(env, body)
        id, time, given = env.values_at("HTTP_WEBHOOK_ID", "HTTP_WEBHOOK_TIMESTAMP", "HTTP_WEBHOOK_SIGNATURE").map(&:to_s)
        signatures = given.split.filter_map { it.delete_prefix("v1,") if it.start_with?("v1,") }
        right = keys.map { |key| Base64.strict_encode64(OpenSSL::HMAC.digest("SHA256", key, "#{id}.#{time}.#{body}")) }
        fresh = (Time.now.to_i - time.to_i).abs <= MAX_AGE
        valid = !id.empty? && fresh && signatures.product(right).any? { |a, b| Rack::Utils.secure_compare(a, b) }
        raise HTTPError.new(400, "The signature is wrong") unless valid
      end

      # Since September 2026, the key is the part after whsec_, decoded. With older secrets, it is the whole text.
      def keys
        secret = @webhook_secret || Payments.webhook_secret(:polar_webhook_secret, hint: "`polar webhook listen` prints one for development.")
        decoded = secret.start_with?("whsec_") ? Base64.decode64(secret.delete_prefix("whsec_")) : ""
        [secret, (decoded if decoded.bytesize >= 16)].compact
      end

      def time(text) = text && Time.iso8601(text)

      def call(method, path, data = nil, accept: [])
        uri = URI("#{@server || SERVERS.fetch(Oba.settings.polar_server)}#{path}")
        token = @token || Payments.setting(:polar_access_token, hint: "Put an access token from sandbox.polar.sh in .env.")
        headers = { "authorization" => "Bearer #{token}", "accept" => "application/json", "content-type" => "application/json", "polar-version" => VERSION }
        response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 10, read_timeout: 20) do |http|
          http.send_request(method, uri.request_uri, data && ::JSON.generate(data), headers)
        end
        answer = ::JSON.parse(response.body.to_s.empty? ? "{}" : response.body)
        return answer if response.is_a?(Net::HTTPSuccess) || accept.include?(answer["error"])
        raise Failed, "Polar answered #{response.code} to #{method} #{uri.path}: #{reason(answer)}"
      rescue ::JSON::ParserError
        raise Failed, "Polar answered #{response.code} to #{method} #{uri.path}"
      end

      # Without the values that were sent, because this is written to the log.
      def reason(answer)
        detail = answer["detail"]
        detail.is_a?(Array) ? detail.map { "#{Array(it["loc"]).join(".")} #{it["msg"]}" }.join(", ") : answer["error"]
      end
    end
  end
end
