begin
  require "stripe"
rescue LoadError
  raise Oba::SetupError.new("Payments need the stripe gem", hint: "Run: bundle add stripe")
end

module Oba
  # One-time payments and subscriptions on Stripe's own pages. `oba add stripe` creates the files an app needs.
  #   redirect Oba::Stripe.checkout_url(current_user, plan: :pro), away: true
  module Stripe
    # Stripe keeps retrying a failed payment while a subscription is past_due, so access stays until it gives up.
    GIVES_ACCESS = %w[active trialing past_due].freeze
    LABEL = "oba_kxwmvtqz" # shows up in Stripe's dashboard beside checkouts made by oba

    class << self
      attr_writer :client # for tests

      def client
        @client ||= begin
          key = Oba.settings.stripe_secret_key
          raise SetupError.new("STRIPE_SECRET_KEY is missing", hint: "Put a restricted key from a Stripe sandbox in .env.") unless key
          ::Stripe::StripeClient.new(key)
        end
      end

      def pricing_path = Oba.app!.stripe_options[:pricing]
      def subscriptions(user) = Database::Subscription.where(user_id: user.id)
      # The one that gives access now, or nil. It has `plan`, `status`, `renews_at` and `ends_at`.
      def subscription(user) = subscriptions(user).where(status: GIVES_ACCESS).order(synced_at: :desc).first
      def subscribed?(user) = subscriptions(user).exists?(status: GIVES_ACCESS)
      def on_plan?(user, plans) = subscriptions(user).exists?(status: GIVES_ACCESS, plan: Array(plans).map(&:to_s))

      # The address of a payment page for a plan. The browser may choose the plan's name, never the price.
      # Somebody who already pays goes to the customer portal, so that nobody pays twice.
      def checkout_url(user, plan:, every: nil, success: "/", cancel: pricing_path)
        price = price_of(plan, every) || raise(HTTPError.new(422, "Unknown plan"))
        return portal_url(user, back: cancel) if subscribed?(user)
        checkout(user, price, "subscription", success, cancel)
      end

      # A payment page for something that is paid once. `price` must come from your code or database.
      def payment_url(user, price:, success: "/", cancel: "/", **options) = checkout(user, price, "payment", success, cancel, **options)

      # Stripe's page for changing the card, switching plans and cancelling.
      def portal_url(user, back: "/") = client.v1.billing_portal.sessions.create({ customer: customer_id(user), return_url: address(back) }).url

      # Ends all subscriptions now. Call it before deleting a user, or Stripe keeps charging them.
      def cancel(user)
        subscriptions(user).where(status: GIVES_ACCESS + ["unpaid"]).pluck(:id).each { client.v1.subscriptions.cancel(it) }
        sync(user.id)
      end

      # Copies a user's subscriptions from Stripe. The answer that was asked for last wins, whatever order webhooks arrive in.
      def sync(user_id)
        customer = Database::StripeCustomer.where(user_id:).pick(:id) or return
        asked_at = Time.now
        client.v1.subscriptions.list({ customer:, status: "all", limit: 100 }).data.each do |sub|
          item = sub.items.data.first
          row = { id: sub.id, user_id:, plan: plan_of(item.price.id), status: sub.status, renews_at: Time.at(item.current_period_end),
            ends_at: sub.cancel_at && Time.at(sub.cancel_at), synced_at: asked_at }
          Database::Subscription.upsert(row, on_duplicate: Arel.sql(
            "plan = excluded.plan, status = excluded.status, renews_at = excluded.renews_at, ends_at = excluded.ends_at, " \
            "synced_at = excluded.synced_at WHERE subscriptions.synced_at < excluded.synced_at"
          ))
        end
      end

      private

      # Where Stripe sends people afterwards: a page of this site, or the full address of an app that uses the API.
      def address(page)
        return page if page.match?(%r{\A[a-z][a-z0-9+.\-]*://}i)
        return Oba.url(page) if Oba.app!.website?
        raise SetupError.new("Stripe needs a page to send people back to, and an API has none",
          hint: 'Add your app\'s address in app.rb: stripe plans: { ... }, pricing: "https://your-app.com/pricing"')
      end

      def checkout(user, price, mode, success, cancel, **options)
        client.v1.checkout.sessions.create({
          mode:, customer: customer_id(user), line_items: [{ price:, quantity: 1 }],
          success_url: address(success), cancel_url: address(cancel), integration_identifier: LABEL, **options
        }).url
      end

      def customer_id(user)
        saved = Database::StripeCustomer.where(user_id: user.id).pick(:id)
        return saved if saved
        # The same key gives the same customer, even when somebody clicks twice.
        key = Oba.sign("#{user.id}:#{user.email}", purpose: "stripe-customer")
        id = client.v1.customers.create({ email: user.email }, { idempotency_key: key }).id
        Database::StripeCustomer.insert({ id:, user_id: user.id })
        Database::StripeCustomer.where(user_id: user.id).pick(:id)
      end

      # plans: { pro: "price_1" } or { pro: { month: "price_1", year: "price_2" } }
      def price_of(plan, every)
        _, price = Oba.app!.stripe_options[:plans].find { |name, _| name.to_s == plan.to_s }
        return price unless price.is_a?(Hash)
        every ? price.find { |name, _| name.to_s == every.to_s }&.last : price.values.first
      end

      def plan_of(price_id)
        name, = Oba.app!.stripe_options[:plans].find { |_, price| (price.is_a?(Hash) ? price.values : [price]).include?(price_id) }
        Oba.log.warn("a Stripe price is not in app.rb", price: price_id) unless name
        name.to_s
      end
    end

    # Receives Stripe's messages. Access depends on them, because a customer can pay and never come back to the site.
    #
    #   # web/stripe/webhook/post.rb
    #   kind :stripe_webhook
    #   access :public                      # the signature is the login
    #   paid do |user, checkout| ... end    # a one-time payment arrived
    #   problem do |user, event| ... end    # a refund, dispute or fraud warning
    class Webhook < Endpoint
      PAID = %w[checkout.session.completed checkout.session.async_payment_succeeded].freeze
      PROBLEMS = %w[charge.refunded charge.dispute.created radar.early_fraud_warning.created].freeze
      SUBSCRIPTION = %w[customer.subscription.created customer.subscription.updated customer.subscription.deleted
        customer.subscription.paused customer.subscription.resumed invoice.paid invoice.payment_failed].freeze
      EVENTS = PAID + PROBLEMS + SUBSCRIPTION

      blocks :paid, :problem

      def run
        event = verified_event
        return text("ignored") unless EVENTS.include?(event.type)
        object = event.data.object
        user = ::User.find_by(id: Database::StripeCustomer.where(id: customer_of(object)).pick(:user_id))
        return text("unknown customer") unless user
        # Asks Stripe for the current state, before the transaction, because the network is slow.
        Stripe.sync(user.id) if SUBSCRIPTION.include?(event.type) || PAID.include?(event.type)
        ActiveRecord::Base.transaction do
          # Stripe can send an event twice. If your method fails, this is undone and Stripe tries again.
          next if Database::StripeEvent.insert({ id: event.id }, returning: :id).empty?
          paid(user, object) if PAID.include?(event.type) && object.mode == "payment" && object.payment_status != "unpaid"
          problem(user, event) if PROBLEMS.include?(event.type)
        end
        text("ok")
      end

      private

      def verified_event
        secret = Oba.settings.stripe_webhook_secret || ("whsec_test" if Oba.test?)
        raise SetupError.new("STRIPE_WEBHOOK_SECRET is missing", hint: "`stripe listen` prints one for development.") unless secret
        ::Stripe::Webhook.construct_event(request.body.read, request.env["HTTP_STRIPE_SIGNATURE"].to_s, secret)
      rescue ::Stripe::SignatureVerificationError, ::JSON::ParserError
        raise HTTPError.new(400, "The signature is wrong")
      end

      # Disputes and fraud warnings only name the charge.
      def customer_of(object)
        return object.customer if object.respond_to?(:customer)
        charge = object.respond_to?(:charge) && object.charge
        charge && Stripe.client.v1.charges.retrieve(charge.to_s).customer
      end
    end
  end
end
