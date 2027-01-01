require_relative "helper"

WEBHOOKS = [] # filled by web/payments/webhook/post.rb

# The real stripe gem talks to this small copy of Stripe.
class FakeStripe
  class << self
    attr_accessor :requests, :subscriptions
  end

  def call(env)
    request = Rack::Request.new(env)
    self.class.requests << [request.request_method, request.path, request.params]
    answer = case [request.request_method, request.path]
    in ["POST", "/v1/customers"] then { id: "cus_1", object: "customer" }
    in ["POST", "/v1/checkout/sessions"] then { id: "cs_1", object: "checkout.session", url: "https://checkout.stripe.com/1" }
    in ["POST", "/v1/billing_portal/sessions"] then { id: "bps_1", object: "billing_portal.session", url: "https://billing.stripe.com/1" }
    in ["GET", "/v1/subscriptions"] then { object: "list", data: self.class.subscriptions, has_more: false, url: "/v1/subscriptions" }
    in ["GET", "/v1/charges/ch_1"] then { id: "ch_1", object: "charge", customer: "cus_1" }
    end
    [200, { "content-type" => "application/json" }, [JSON.generate(answer)]]
  end
end

class StripeTest < Oba::Test
  PORT = serve(FakeStripe.new)

  def setup
    Oba::Payments.provider = Oba::Payments::Stripe.new(client: Stripe::StripeClient.new("rk_test_1", api_base: "http://127.0.0.1:#{PORT}"))
    FakeStripe.requests = []
    FakeStripe.subscriptions = []
    WEBHOOKS.clear
    @user = create_user
  end

  def subscription(status, price: "price_year", id: "sub_1")
    { id:, object: "subscription", status:, cancel_at: nil, items: { object: "list", data: [{ id: "si_1", object: "subscription_item", current_period_end: Time.now.to_i + 999, price: { id: price, object: "price" } }] } }
  end

  def event(type, object, id: "evt_#{SecureRandom.hex(4)}", secret: "whsec_test", time: Time.now)
    body = JSON.generate({ id:, object: "event", type:, data: { object: } })
    signature = Stripe::Webhook::Signature.compute_signature(time, body, secret)
    @browser.post("/payments/webhook", body, "CONTENT_TYPE" => "application/json", "HTTP_STRIPE_SIGNATURE" => "t=#{time.to_i},v1=#{signature}")
    @response = @browser.last_response
  end

  def customer! = Oba::Database::PaymentCustomer.create!(provider: "stripe", uid: "cus_1", user_id: @user.id)

  def test_checkout_uses_the_servers_price
    assert_equal "https://checkout.stripe.com/1", Oba::Payments.checkout_url(@user, plan: "pro", every: "year")
    sent = FakeStripe.requests.last.last
    assert_equal "price_year", sent["line_items"]["0"]["price"]
    assert_equal ["subscription", "cus_1"], sent.values_at("mode", "customer")
    refute sent.key?("payment_method_types")
    Oba::Payments.checkout_url(@user, plan: "team")
    assert_equal 1, FakeStripe.requests.count { it[1] == "/v1/customers" }, "one customer per user"
    assert_raises(Oba::HTTPError) { Oba::Payments.checkout_url(@user, plan: "price_evil") }
    assert_raises(Oba::HTTPError) { Oba::Payments.checkout_url(@user, plan: "pro", every: "day") }
  end

  def test_an_api_sends_people_back_to_another_site
    Oba::Payments.checkout_url(@user, plan: "pro", success: "https://app.example.com/done", cancel: "myapp://pricing")
    assert_equal ["https://app.example.com/done", "myapp://pricing"], FakeStripe.requests.last.last.values_at("success_url", "cancel_url")
    Oba.app!.define_singleton_method(:website?) { false }
    error = assert_raises(Oba::SetupError) { Oba::Payments.portal_url(@user, back: "/pricing") }
    assert_includes error.hint, "pricing:"
  ensure
    Oba.app!.singleton_class.remove_method(:website?)
  end

  def test_a_subscription_opens_and_closes_pages
    login @user
    get "/pro"
    assert_redirect "/pricing"
    customer!
    FakeStripe.subscriptions = [subscription("active")]
    event("customer.subscription.created", { object: "subscription", customer: "cus_1", status: "incomplete" })
    assert_status 200
    get "/pro"
    assert_status 200
    assert_match "billing.stripe.com", Oba::Payments.checkout_url(@user, plan: "pro"), "nobody pays twice"
    FakeStripe.subscriptions = [subscription("canceled")]
    event("customer.subscription.deleted", { object: "subscription", customer: "cus_1" })
    get "/pro"
    assert_redirect "/pricing"
  end

  def test_an_older_answer_never_wins
    customer!
    FakeStripe.subscriptions = [subscription("canceled")]
    Oba::Payments.sync(@user.id)
    Oba::Database::Subscription.update_all(synced_at: Time.now + 60) # a later request already saved its answer
    FakeStripe.subscriptions = [subscription("active")]
    Oba::Payments.sync(@user.id)
    assert_equal "canceled", Oba::Database::Subscription.pick(:status)
  end

  def test_signatures
    payment = { id: "cs_1", object: "checkout.session", customer: "cus_1", mode: "payment", payment_status: "paid" }
    customer!
    event("checkout.session.completed", payment, secret: "wrong")
    assert_status 400
    event("checkout.session.completed", payment, time: Time.now - 3600)
    assert_status 400
    assert_empty WEBHOOKS
  end

  def test_payments_count_once_and_only_when_paid
    customer!
    payment = { id: "cs_1", object: "checkout.session", customer: "cus_1", mode: "payment", payment_status: "unpaid" }
    event("checkout.session.completed", payment)
    assert_empty WEBHOOKS
    2.times { event("checkout.session.async_payment_succeeded", payment.merge(payment_status: "paid"), id: "evt_same") }
    assert_equal [[:paid, @user.id, "cs_1"]], WEBHOOKS
  end

  def test_a_failed_event_can_be_sent_again
    customer!
    payment = { id: "cs_broken", object: "checkout.session", customer: "cus_1", mode: "payment", payment_status: "paid" }
    assert_raises(RuntimeError) { event("checkout.session.completed", payment, id: "evt_retry") }
    event("checkout.session.completed", payment, id: "evt_retry")
    assert_status 200
    assert_equal 2, WEBHOOKS.size
  end

  def test_problems_and_strangers
    customer!
    event("charge.dispute.created", { id: "dp_1", object: "dispute", charge: "ch_1" })
    assert_equal [[:problem, @user.id, "charge.dispute.created"]], WEBHOOKS
    event("charge.refunded", { id: "ch_2", object: "charge", customer: "cus_unknown" })
    assert_status 200
    event("some.other.event", { id: "x", object: "x" })
    assert_status 200
    assert_equal 1, WEBHOOKS.size
  end
end

# A small copy of Polar.
class FakePolar
  class << self
    attr_accessor :requests, :subscriptions, :customers
  end

  def call(env)
    request = Rack::Request.new(env)
    body = request.body&.read.to_s
    sent = body.empty? ? request.query_string : JSON.parse(body)
    self.class.requests << ["#{request.request_method} #{request.path}", sent]
    status, answer = case "#{request.request_method} #{request.path}"
    when "GET /v1/customers/" then [200, { items: self.class.customers }]
    when "POST /v1/customers/" then [201, { id: "c1" }]
    when "POST /v1/checkouts/" then sent["products"] == ["bad"] ? [422, { detail: [{ loc: %w[body products], msg: "No such product", input: "private" }] }] : [201, { url: "https://polar.sh/checkout/1" }]
    when "POST /v1/customer-sessions/" then [201, { customer_portal_url: "https://polar.sh/portal/1" }]
    when "GET /v1/subscriptions/" then [200, { items: self.class.subscriptions }]
    when "DELETE /v1/subscriptions/s1" then [403, { error: "AlreadyCanceledSubscription", detail: "x" }]
    end
    [status, { "content-type" => "application/json" }, [JSON.generate(answer)]]
  end
end

class PolarTest < Oba::Test
  PORT = serve(FakePolar.new)

  def setup
    Oba::Payments.provider = Oba::Payments::Polar.new(server: "http://127.0.0.1:#{PORT}", token: "polar_oat_1")
    FakePolar.requests, FakePolar.subscriptions, FakePolar.customers = [], [], []
    WEBHOOKS.clear
    @user = create_user
  end

  def customer! = Oba::Database::PaymentCustomer.create!(provider: "polar", uid: "c1", user_id: @user.id)
  def subscription(status) = { id: "s1", product_id: "price_year", status:, current_period_end: "2027-02-01T00:00:00Z", ends_at: nil }

  def event(type, data, id: SecureRandom.hex(4), key: "whsec_test", time: Time.now.to_i)
    body = JSON.generate({ type:, data: })
    signature = Base64.strict_encode64(OpenSSL::HMAC.digest("SHA256", key, "#{id}.#{time}.#{body}"))
    @browser.post("/payments/webhook", body, "CONTENT_TYPE" => "application/json", "HTTP_WEBHOOK_ID" => id, "HTTP_WEBHOOK_TIMESTAMP" => time.to_s, "HTTP_WEBHOOK_SIGNATURE" => "v1,#{signature}")
    @response = @browser.last_response
  end

  def test_checkout_and_portal
    assert_equal "https://polar.sh/checkout/1", Oba::Payments.checkout_url(@user, plan: "pro", every: "year")
    assert_equal({ "products" => ["price_year"], "customer_id" => "c1", "success_url" => "#{Oba.site.url}/", "return_url" => "#{Oba.site.url}/pricing" }, FakePolar.requests.last.last)
    Oba::Payments.payment_url(@user, price: "book", metadata: { book_id: 5 })
    assert_equal({ "book_id" => 5 }, FakePolar.requests.last.last["metadata"])
    assert_equal "https://polar.sh/portal/1", Oba::Payments.portal_url(@user)
    assert_equal 1, FakePolar.requests.count { it.first == "POST /v1/customers/" }, "one customer per user"
    error = assert_raises(Oba::Payments::Polar::Failed) { Oba::Payments.payment_url(@user, price: "bad") }
    assert_includes error.message, "No such product"
    refute_includes error.message, "private"
  end

  def test_an_old_customer_belongs_to_whoever_proved_the_email
    FakePolar.customers = [{ id: "old" }]
    stranger = create_user(verified_at: nil)
    assert_raises(Oba::HTTPError) { Oba::Payments.portal_url(stranger) }
    Oba::Payments.portal_url(@user)
    assert_equal "old", FakePolar.requests.last.last["customer_id"]
    assert_raises(Oba::HTTPError, "one customer never belongs to two users") { Oba::Payments.portal_url(create_user) }
  end

  def test_a_subscription_opens_and_closes_pages
    customer!
    login @user
    FakePolar.subscriptions = [subscription("active")]
    event("subscription.active", { customer_id: "c1" })
    assert_status 200
    assert_includes FakePolar.requests.last.last, "status=canceled"
    get "/pro"
    assert_status 200
    FakePolar.subscriptions = [subscription("canceled")]
    Oba::Payments.cancel(@user)
    get "/pro"
    assert_redirect "/pricing"
  end

  def test_payments_and_problems
    customer!
    order = { id: "o1", customer_id: "c1", billing_reason: "purchase", total_amount: 500, currency: "usd", metadata: {} }
    2.times { event("order.paid", order, id: "same") }
    event("order.paid", order.merge(billing_reason: "subscription_cycle"))
    event("dispute.created", { id: "d1", customer: { id: "c1" } })
    event("order.refunded", order.merge(customer_id: "unknown"))
    event("product.created", { id: "x" })
    assert_status 200
    assert_equal [[:paid, @user.id, "o1"], [:problem, @user.id, "dispute.created"]], WEBHOOKS
  end

  def test_signatures
    customer!
    order = { id: "o1", customer_id: "c1", billing_reason: "purchase", metadata: {} }
    event("order.paid", order, key: "wrong")
    assert_status 400
    event("order.paid", order, key: "") # an empty key must never work
    assert_status 400
    event("order.paid", order, time: Time.now.to_i - 3600)
    assert_status 400
    post "/payments/webhook", { id: "x" }
    assert_status 400
    assert_empty WEBHOOKS
  end

  def test_both_kinds_of_secrets
    key = SecureRandom.random_bytes(32)
    secret = "whsec_#{Base64.strict_encode64(key)}"
    Oba::Payments.provider = Oba::Payments::Polar.new(webhook_secret: secret)
    [key, secret].each do |signs_with|
      event("product.created", {}, key: signs_with)
      assert_status 200
    end
  end
end
