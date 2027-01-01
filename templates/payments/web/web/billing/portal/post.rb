# POST /billing/portal
access :user

run do
  redirect Oba::Payments.portal_url(current_user, back: "/pricing"), away: true
end
