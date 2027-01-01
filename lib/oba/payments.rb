module Oba
  # One-time payments and subscriptions on the provider's own pages. `oba add stripe` or `oba add polar` creates the files.
  #   redirect Oba::Payments.checkout_url(current_user, plan: :pro), away: true
  #
  # This file owns the rules: who has access, one customer per user, every event once. The provider is a small adapter:
  #   name                                  -> "stripe", stored beside its customers and subscriptions
  #   create_customer(user)                 -> the provider's ID for this user
  #   checkout_url(customer:, price:, subscription:, success:, cancel:, **options) -> address
  #   portal_url(customer:, back:)          -> address
  #   subscriptions(customer)               -> a list of Payments::Subscription, also the ended ones
  #   cancel(subscription_id)               ends it now
  #   event(request)                        -> a Payments::Event, or nil for a message that doesn't matter.
  #                                            Raises HTTPError 400 if the signature is wrong
  module Payments
    autoload :Stripe, "oba/payments/stripe"
    autoload :Polar, "oba/payments/polar"

    BUILT_IN = { stripe: -> { Stripe.new }, polar: -> { Polar.new } }.freeze

    # Providers keep retrying a failed payment while a subscription is past_due, so access stays until they give up.
    GIVES_ACCESS = %w[active trialing past_due].freeze
    CAN_CHARGE = (GIVES_ACCESS + %w[unpaid paused]).freeze

    # `price` is what stands in app.rb. `status` is one of Stripe's words, such as active, past_due or canceled.
    Subscription = Struct.new(:id, :price, :status, :renews_at, :ends_at, keyword_init: true)
    # `amount` is in the smallest unit, such as cents. `raw` is the provider's own object.
    Payment = Struct.new(:id, :amount, :currency, :metadata, :raw, keyword_init: true)
    # kind: :paid (with a `payment`), :subscription (something changed) or :problem
    Event = Struct.new(:id, :type, :customer, :kind, :payment, :raw, keyword_init: true)

    class << self
      attr_writer :provider # for tests

      def provider
        @provider ||= begin
          chosen = Oba.app!.payment_options[:provider]
          chosen.is_a?(Symbol) ? BUILT_IN.fetch(chosen).call : chosen
        end
      end

      def pricing_path = Oba.app!.payment_options[:pricing]
      def subscriptions(user) = Database::Subscription.where(provider: provider.name, user_id: user.id)
      # The one that gives access now, or nil. It has `plan`, `status`, `renews_at` and `ends_at`.
      def subscription(user) = subscriptions(user).where(status: GIVES_ACCESS).order(synced_at: :desc).first
      def subscribed?(user) = subscriptions(user).exists?(status: GIVES_ACCESS)
      def on_plan?(user, plans) = subscriptions(user).exists?(status: GIVES_ACCESS, plan: Array(plans).map(&:to_s))

      # The address of a payment page for a plan. The browser may choose the plan's name, never the price.
      # Somebody who already pays goes to the customer portal, so that nobody pays twice.
      def checkout_url(user, plan:, every: nil, success: "/", cancel: pricing_path)
        price = price_of(plan, every) || raise(HTTPError.new(422, "Unknown plan"))
        return portal_url(user, back: cancel) if subscribed?(user)
        checkout(user, price, true, success, cancel)
      end

      # A payment page for something that is paid once. `price` must come from your code or database.
      # Other options, such as `metadata`, go to the provider unchanged.
      def payment_url(user, price:, success: "/", cancel: "/", **options) = checkout(user, price, false, success, cancel, **options)

      # The provider's page for changing the card, switching plans and cancelling.
      def portal_url(user, back: "/") = provider.portal_url(customer: customer_id(user), back: address(back))

      # Ends all subscriptions now. Call it before deleting a user, or the provider keeps charging them.
      def cancel(user)
        subscriptions(user).where(status: CAN_CHARGE).pluck(:id).each { provider.cancel(it) }
        sync(user.id)
      end

      # Copies a user's subscriptions from the provider. The answer that was asked for last wins, whatever order webhooks arrive in.
      def sync(user_id)
        customer = Database::PaymentCustomer.where(provider: provider.name, user_id:).pick(:uid) or return
        asked_at = Time.now
        provider.subscriptions(customer).each do |sub|
          row = { id: sub.id, provider: provider.name, user_id:, plan: plan_of(sub.price), status: sub.status,
            renews_at: sub.renews_at, ends_at: sub.ends_at, synced_at: asked_at }
          Database::Subscription.upsert(row, on_duplicate: Arel.sql(
            "plan = excluded.plan, status = excluded.status, renews_at = excluded.renews_at, ends_at = excluded.ends_at, " \
            "synced_at = excluded.synced_at WHERE subscriptions.synced_at < excluded.synced_at"
          ))
        end
      end

      def user_of(customer) = ::User.find_by(id: Database::PaymentCustomer.where(provider: provider.name, uid: customer).pick(:user_id))

      # Reads a setting that an adapter can't work without.
      def setting(name, hint:) = Oba.settings.public_send(name) || raise(SetupError.new("#{name.to_s.upcase} is missing", hint:))

      # Tests sign their events with this secret, so they need no settings.
      def webhook_secret(name, hint:) = Oba.test? ? "whsec_test" : setting(name, hint:)

      private

      # Where the provider sends people afterwards: a page of this site, or the full address of an app that uses the API.
      def address(page)
        return page if page.match?(%r{\A[a-z][a-z0-9+.\-]*://}i)
        return Oba.url(page) if Oba.app!.website?
        raise SetupError.new("The payment page needs a page to send people back to, and an API has none",
          hint: %(Add your app's address in app.rb: payments :#{provider.name}, plans: { ... }, pricing: "https://your-app.com/pricing"))
      end

      def checkout(user, price, subscription, success, cancel, **options)
        success, cancel = address(success), address(cancel)
        provider.checkout_url(customer: customer_id(user), price:, subscription:, success:, cancel:, **options)
      end

      def customer_id(user)
        saved = Database::PaymentCustomer.where(provider: provider.name, user_id: user.id)
        saved.pick(:uid) || begin
          Database::PaymentCustomer.insert({ provider: provider.name, uid: provider.create_customer(user), user_id: user.id })
          saved.pick(:uid) || raise(HTTPError.new(422, "Another account already pays with this email"))
        end
      end

      # plans: { pro: "price_1" } or { pro: { month: "price_1", year: "price_2" } }
      def price_of(plan, every)
        _, price = Oba.app!.payment_options[:plans].find { |name, _| name.to_s == plan.to_s }
        return price unless price.is_a?(Hash)
        every ? price.find { |name, _| name.to_s == every.to_s }&.last : price.values.first
      end

      def plan_of(price_id)
        name, = Oba.app!.payment_options[:plans].find { |_, price| (price.is_a?(Hash) ? price.values : [price]).include?(price_id) }
        Oba.log.warn("a price is not in app.rb", price: price_id) unless name
        name.to_s
      end
    end

    # Receives the provider's messages. Access depends on them, because a customer can pay and never come back to the site.
    #
    #   # web/payments/webhook/post.rb
    #   kind :payment_webhook
    #   access :public                      # the signature is the login
    #   paid do |user, payment| ... end     # a one-time payment arrived
    #   problem do |user, event| ... end    # a refund, dispute or fraud warning
    class Webhook < Endpoint
      blocks :paid, :problem

      def run
        event = Payments.provider.event(request) or return text("ignored")
        user = Payments.user_of(event.customer) or return text("unknown customer")
        # Asks the provider for the current state, before the transaction, because the network is slow.
        Payments.sync(user.id) if event.kind == :subscription
        ActiveRecord::Base.transaction do
          # An event can arrive twice. If your method fails, this is undone and the provider tries again.
          next if Database::PaymentEvent.insert({ id: event.id }, returning: :id).empty?
          paid(user, event.payment) if event.kind == :paid
          problem(user, event) if event.kind == :problem
        end
        text("ok")
      end
    end
  end
end
