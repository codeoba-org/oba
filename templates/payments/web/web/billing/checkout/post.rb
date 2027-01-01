# POST /billing/checkout
access :user
limit 10, per: 3600, by: :user

input do
  string :plan, required: true
end

run do
  redirect Oba::Payments.checkout_url(current_user, plan: input.plan, success: "/pricing"), away: true
end
