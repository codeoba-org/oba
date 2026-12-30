# POST /billing/portal
access :user

run do
  redirect Oba::Stripe.portal_url(current_user, back: "/pricing"), away: true
end
