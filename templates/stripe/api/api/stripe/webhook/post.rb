# POST /api/stripe/webhook
kind :stripe_webhook
access :public # Stripe signs every message, and oba checks it

# A one-time payment arrived. Runs in a transaction, once per payment.
paid do |user, checkout|
  Oba.log.info("paid", user: user.id, amount: checkout.amount_total, currency: checkout.currency)
end

# A refund, a dispute or a fraud warning. Decide what should happen in your app.
problem do |user, event|
  Oba.log.warn("payment problem", user: user.id, type: event.type, event: event.id)
end
