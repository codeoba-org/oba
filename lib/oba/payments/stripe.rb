begin
  require "stripe"
rescue LoadError
  raise Oba::SetupError.new("Payments with Stripe need the stripe gem", hint: "Run: bundle add stripe")
end

module Oba
  module Payments
    # Stripe's Checkout and customer portal, through the official gem. A price in app.rb is a price ID: "price_123".
    class Stripe
      LABEL = "oba_kxwmvtqz" # shows up in Stripe's dashboard beside checkouts made by oba
      PAID = %w[checkout.session.completed checkout.session.async_payment_succeeded].freeze
      PROBLEMS = %w[charge.refunded charge.dispute.created radar.early_fraud_warning.created].freeze
      SUBSCRIPTION = %w[customer.subscription.created customer.subscription.updated customer.subscription.deleted
        customer.subscription.paused customer.subscription.resumed invoice.paid invoice.payment_failed].freeze

      def initialize(client: nil) = @client = client
      def name = "stripe"

      def create_customer(user)
        # The same key gives the same customer, even when somebody clicks twice.
        key = Oba.sign("#{user.id}:#{user.email}", purpose: "stripe-customer")
        client.v1.customers.create({ email: user.email }, { idempotency_key: key }).id
      end

      def checkout_url(customer:, price:, subscription:, success:, cancel:, **options)
        client.v1.checkout.sessions.create({
          mode: subscription ? "subscription" : "payment", customer:, line_items: [{ price:, quantity: 1 }],
          success_url: success, cancel_url: cancel, integration_identifier: LABEL, **options
        }).url
      end

      def portal_url(customer:, back:) = client.v1.billing_portal.sessions.create({ customer:, return_url: back }).url

      def subscriptions(customer)
        client.v1.subscriptions.list({ customer:, status: "all", limit: 100 }).data.map do |sub|
          item = sub.items.data.first
          Subscription.new(id: sub.id, price: item.price.id, status: sub.status, renews_at: Time.at(item.current_period_end),
            ends_at: sub.cancel_at && Time.at(sub.cancel_at))
        end
      end

      def cancel(id) = client.v1.subscriptions.cancel(id)

      def event(request)
        secret = Payments.webhook_secret(:stripe_webhook_secret, hint: "`stripe listen` prints one for development.")
        event = ::Stripe::Webhook.construct_event(request.body.read, request.env["HTTP_STRIPE_SIGNATURE"].to_s, secret)
        kind = kind_of_event(event) or return
        object = event.data.object
        payment = payment(object) if kind == :paid
        Event.new(id: event.id, type: event.type, customer: customer_of(object), kind:, payment:, raw: event)
      rescue ::Stripe::SignatureVerificationError, ::JSON::ParserError
        raise HTTPError.new(400, "The signature is wrong")
      end

      private

      def client
        @client ||= ::Stripe::StripeClient.new(Payments.setting(:stripe_secret_key, hint: "Put a restricted key from a Stripe sandbox in .env."))
      end

      def kind_of_event(event)
        return :problem if PROBLEMS.include?(event.type)
        return :subscription if SUBSCRIPTION.include?(event.type)
        return unless PAID.include?(event.type)
        return :subscription if event.data.object.mode == "subscription"
        # Some ways to pay take days. Another event arrives when the money does.
        :paid if event.data.object.mode == "payment" && event.data.object.payment_status != "unpaid"
      end

      def payment(checkout)
        read = ->(name) { checkout.respond_to?(name) ? checkout.public_send(name) : nil }
        Payment.new(id: checkout.id, amount: read.(:amount_total), currency: read.(:currency),
          metadata: read.(:metadata).to_h.transform_keys(&:to_s), raw: checkout)
      end

      # Disputes and fraud warnings only name the charge.
      def customer_of(object)
        return object.customer if object.respond_to?(:customer)
        charge = object.respond_to?(:charge) && object.charge
        charge && client.v1.charges.retrieve(charge.to_s).customer
      end
    end
  end
end
