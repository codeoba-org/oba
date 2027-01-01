# POST /api/billing/checkout
# Answers with the address of the payment page. Open it in a browser.
limit 10, per: 3600, by: :user

input do
  string :plan, required: true
end

show url: :string

run do
  { url: Oba::Payments.checkout_url(current_user, plan: input.plan, success: Oba::Payments.pricing_path) }
end
