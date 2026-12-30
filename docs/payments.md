# Payments

oba uses Stripe's own pages for paying and for managing a subscription, so card numbers never reach your server.

## Set up

```
oba add stripe
bundle add stripe
oba migrate
```

This writes a pricing page, the actions behind its buttons, the webhook and a test.

1. In Stripe, create a **sandbox** for development. It is separate from your real account, and nothing in it costs money.
   Without an account, `stripe sandbox create` in the [Stripe CLI](https://docs.stripe.com/stripe-cli) makes one.
2. Create one product per plan, with its prices. Put the price ids in `app.rb`:

   ```ruby
   stripe plans: { pro: "price_123" }
   stripe plans: { pro: { month: "price_123", year: "price_456" } }, pricing: "/pricing"
   ```

3. Create a **restricted key** (`rk_...`) instead of using the secret key, so that a leaked key can do less. It needs
   write access to Customers, Checkout Sessions, Customer portal and Subscriptions, and read access to Charges.
4. Run `stripe listen --forward-to localhost:3000/stripe/webhook`. It prints a secret that starts with `whsec_`.
5. Put both in `.env`:

   ```
   STRIPE_SECRET_KEY=rk_test_...
   STRIPE_WEBHOOK_SECRET=whsec_...
   ```

6. Turn on the [customer portal](https://dashboard.stripe.com/test/settings/billing/portal) in Stripe.

## Subscriptions

```ruby
access plan: :pro                             # others go to the pricing page
Oba::Stripe.on_plan?(current_user, :pro)
Oba::Stripe.subscribed?(current_user)

redirect Oba::Stripe.checkout_url(current_user, plan: :pro, every: :year, success: "/welcome"), away: true
redirect Oba::Stripe.portal_url(current_user, back: "/pricing"), away: true
```

- Somebody who already pays is sent to the portal, so nobody buys twice.
- While Stripe retries a failed payment, the customer keeps access. When Stripe gives up, access ends.
- Before you delete a user, call `Oba::Stripe.cancel(user)`.

## In an app with only an API

`oba add stripe` writes these addresses instead of a pricing page:

| Address | Does |
|---|---|
| `GET /api/billing` | the user's plan, and when it renews or ends |
| `POST /api/billing/checkout` with `{ "plan": "pro" }` | answers with the `url` of Stripe's payment page |
| `POST /api/billing/portal` | answers with the `url` where people change their card or cancel |
| `POST /api/stripe/webhook` | for Stripe. Forward to it: `stripe listen --forward-to localhost:3000/api/stripe/webhook` |

Your website or mobile app opens the `url`. Afterwards Stripe sends people back to your pricing page, so give its full address:

```ruby
stripe plans: { pro: "price_123" }, pricing: "https://your-app.com/pricing"
```

An address of a mobile app, such as `myapp://pricing`, may not be accepted by Stripe. Use a web page that opens your app.

## Something that is paid once

```ruby
redirect Oba::Stripe.payment_url(current_user, price: "price_789", success: "/thanks", metadata: { book_id: 5 }), away: true
```

Give the customer what they bought in the webhook, never on the success page: people close the browser, and some
payments take days.

```ruby
# in web/stripe/webhook/post.rb
kind :stripe_webhook
access :public

paid do |user, checkout|
  Purchase.create!(user:, book_id: checkout.metadata["book_id"])
end

problem do |user, event|      # a refund, a dispute or a fraud warning
  Oba.log.warn("payment problem", user: user.id, type: event.type)
end
```

oba checks the signature and calls `paid` once per payment, in a transaction. If your code fails, Stripe tries again.
Never take the price from the browser.

## Tax

oba doesn't collect tax. [Stripe Tax](https://docs.stripe.com/tax) can, but turning it on isn't enough: it calculates
nothing until you have an active registration for each place where you owe tax. Find out where that is first.

## Going online

1. Create the same products in your live account and use their price ids.
2. Create a live restricted key.
3. Add a webhook for `https://your-site.com/stripe/webhook` with these events, and use its secret. Without the webhook,
   people pay and get nothing.

   ```
   checkout.session.completed               customer.subscription.created
   checkout.session.async_payment_succeeded customer.subscription.updated
   charge.refunded                          customer.subscription.deleted
   charge.dispute.created                   customer.subscription.paused
   radar.early_fraud_warning.created        customer.subscription.resumed
   invoice.paid                             invoice.payment_failed
   ```

## Tests

Tests never call Stripe. `test/pricing_test.rb` shows how to test the pages. Before launch, buy something in the
sandbox with the card `4242 4242 4242 4242`.
