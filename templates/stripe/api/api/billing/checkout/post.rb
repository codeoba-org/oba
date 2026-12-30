# POST /api/billing/checkout
# Answers with the address of Stripe's payment page. Open it in a browser.
limit 10, per: 3600, by: :user

input do
  string :plan, required: true
end

show url: :string

run do
  { url: Oba::Stripe.checkout_url(current_user, plan: input.plan, success: Oba::Stripe.pricing_path) }
end
