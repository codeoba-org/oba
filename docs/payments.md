# Payments

People pay on the pages of a payment provider, and manage their subscription there, so card numbers never reach your server.
oba comes with two providers. Your code is the same for both.

| | Stripe | Polar |
|---|---|---|
| Sells in the name of | your company | Polar, which also collects and pays [sales tax](#tax) |
| Good for | everything | software and other digital products |
| Needs | the `stripe` gem | nothing |

## Set up

```
oba add stripe      # or: oba add polar
oba migrate
```

This writes a pricing page, the actions behind its buttons, the webhook and a test. Then choose the provider and your plans in `app.rb`:

```ruby
payments :stripe, plans: { pro: "price_123" }
payments :stripe, plans: { pro: { month: "price_123", year: "price_456" } }, pricing: "/pricing"
```

`pricing:` is the page for people without a plan.

### Stripe

1. Run `bundle add stripe`.
2. In Stripe, create a **sandbox** for development. It is separate from your real account, and nothing in it costs money.
   Without an account, `stripe sandbox create` in the [Stripe CLI](https://docs.stripe.com/stripe-cli) makes one.
3. Create one product per plan, with its prices. Put the price ids in `app.rb`.
4. Create a **restricted key** (`rk_...`) instead of using the secret key, so that a leaked key can do less. It needs
   write access to Customers, Checkout Sessions, Customer portal and Subscriptions, and read access to Charges.
5. Run `stripe listen --forward-to localhost:3000/payments/webhook`. It prints a secret that starts with `whsec_`.
6. Put both in `.env`:

   ```
   STRIPE_SECRET_KEY=rk_test_...
   STRIPE_WEBHOOK_SECRET=whsec_...
   ```

7. Turn on the [customer portal](https://dashboard.stripe.com/test/settings/billing/portal) in Stripe.

### Polar

1. Create an account in the [sandbox](https://sandbox.polar.sh). It is separate from the real Polar, and nothing in it costs money.
2. Create one product per plan. A product has one price, so a plan that is paid by month or by year needs two products.
   Put the **product ids** in `app.rb`: `payments :polar, plans: { pro: "product-id" }`.
3. Create an access token in the settings. It needs `customers:read`, `customers:write`, `checkouts:write`,
   `customer_sessions:write`, `subscriptions:read` and `subscriptions:write`.
4. Run `polar auth login --sandbox`, then `polar webhook listen http://localhost:3000/payments/webhook` with the
   [Polar CLI](https://polar.sh/docs/integrate/sandbox). It prints a secret.
5. Put both in `.env`:

   ```
   POLAR_ACCESS_TOKEN=polar_oat_...
   POLAR_WEBHOOK_SECRET=whsec_...
   ```

Polar has one customer per email. Somebody whose email is already known there must [verify it](login.md) before they can pay.

## Subscriptions

```ruby
access plan: :pro                             # others go to the pricing page
Oba::Payments.on_plan?(current_user, :pro)
Oba::Payments.subscribed?(current_user)

redirect Oba::Payments.checkout_url(current_user, plan: :pro, every: :year, success: "/welcome"), away: true
redirect Oba::Payments.portal_url(current_user, back: "/pricing"), away: true
```

- Somebody who already pays is sent to the portal, so nobody buys twice.
- While the provider retries a failed payment, the customer keeps access. When it gives up, access ends.
- Before you delete a user, call `Oba::Payments.cancel(user)`.

## In an app with only an API

`oba add stripe` and `oba add polar` write these addresses instead of a pricing page:

| Address | Does |
|---|---|
| `GET /api/billing` | the user's plan, and when it renews or ends |
| `POST /api/billing/checkout` with `{ "plan": "pro" }` | answers with the `url` of the payment page |
| `POST /api/billing/portal` | answers with the `url` where people change their card or cancel |
| `POST /api/payments/webhook` | for the provider. Use this address instead of `/payments/webhook` |

Your website or mobile app opens the `url`. Afterwards the provider sends people back to your pricing page, so give its full address:

```ruby
payments :stripe, plans: { pro: "price_123" }, pricing: "https://your-app.com/pricing"
```

An address of a mobile app, such as `myapp://pricing`, may not be accepted. Use a web page that opens your app.

## Something that is paid once

```ruby
redirect Oba::Payments.payment_url(current_user, price: "price_789", success: "/thanks", metadata: { book_id: 5 }), away: true
```

With Polar, `price:` is the id of a product that is paid once. Never take it from the browser.

Give the customer what they bought in the webhook, never on the success page: people close the browser, and some
payments take days.

```ruby
# in web/payments/webhook/post.rb
kind :payment_webhook
access :public

paid do |user, payment|
  Purchase.create!(user:, book_id: payment.metadata["book_id"])
end

problem do |user, event|      # a refund, a dispute or a fraud warning
  Oba.log.warn("payment problem", user: user.id, type: event.type)
end
```

A `payment` has `id`, `amount` (in the smallest unit, such as cents), `currency` and `metadata`. An `event` has `id` and `type`.
Both have `raw`, the provider's own object.

oba checks the signature and calls `paid` once per payment, in a transaction. If your code fails, the provider tries again.

## Tax

Polar sells in its own name, so it collects and pays the sales tax for you.

With Stripe, you sell, and oba doesn't collect tax. [Stripe Tax](https://docs.stripe.com/tax) can, but turning it on isn't enough:
it calculates nothing until you have an active registration for each place where you owe tax. Find out where that is first.

## Going online

Create the same products in the live account, and use their ids. Then add a webhook for
`https://your-site.com/payments/webhook`, and use its secret. Without the webhook, people pay and get nothing.

**Stripe:** create a live restricted key, and choose these events for the webhook:

```
checkout.session.completed               customer.subscription.created
checkout.session.async_payment_succeeded customer.subscription.updated
charge.refunded                          customer.subscription.deleted
charge.dispute.created                   customer.subscription.paused
radar.early_fraud_warning.created        customer.subscription.resumed
invoice.paid                             invoice.payment_failed
```

**Polar:** set `POLAR_SERVER=production`, create a token there, and choose these events:

```
order.paid          subscription.created     subscription.uncanceled  subscription.past_due
order.refunded      subscription.active      subscription.cycled      subscription.paused
dispute.created     subscription.updated     subscription.revoked     subscription.resumed
                    subscription.canceled
```

## Another provider

Give `payments` an object of your own instead of a name. The methods it needs are listed at the top of
`lib/oba/payments.rb` in oba, and `lib/oba/payments/polar.rb` is an example without a gem.

```ruby
payments MyProvider.new, plans: { pro: "123" }
```

An app uses one provider at a time. Changing the line doesn't move anybody: subscriptions at the old provider no longer give access,
but people still pay for them. End or move them first.

## Tests

Tests never call the provider. `test/pricing_test.rb` shows how to test the pages. Before launch, buy something in the
sandbox with the card `4242 4242 4242 4242`.

## From 0.1.0.beta1

Payments were only for Stripe, and had other names. To update an app:

| Before | Now |
|---|---|
| `stripe plans: { ... }` | `payments :stripe, plans: { ... }` |
| `Oba::Stripe` | `Oba::Payments` |
| `kind :stripe_webhook` | `kind :payment_webhook`. The file can stay in `web/stripe/webhook`, so the address in Stripe stays the same |
| `paid do \|user, checkout\|` | `paid do \|user, payment\|`. Stripe's checkout is `payment.raw` |
| `Oba::Google.start(request)` | `Oba::Login.start(:google, request)` |
| `Oba::Google.finish(request)`, `Oba::Google::Failed` | `Oba::Login.finish(:google, request)`, `Oba::Login::Failed` |

The tables have new names, too. Run `oba migrate new rename_payment_tables`, and put this in the file:

```ruby
create_table :payment_customers do |t|
  t.belongs_to :user, null: false, foreign_key: { on_delete: :cascade }
  t.string :provider, null: false
  t.string :uid, null: false
  t.index [:provider, :uid], unique: true
  t.index [:provider, :user_id], unique: true
end
execute "INSERT INTO payment_customers (provider, uid, user_id) SELECT 'stripe', id, user_id FROM stripe_customers"
drop_table :stripe_customers

add_column :subscriptions, :provider, :string, null: false, default: "stripe"
rename_table :stripe_events, :payment_events
```
