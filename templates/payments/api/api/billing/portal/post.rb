# POST /api/billing/portal
# Answers with the address of the page where people change their card or cancel. Open it in a browser.
limit 10, per: 3600, by: :user

show url: :string

run do
  { url: Oba::Payments.portal_url(current_user, back: Oba::Payments.pricing_path) }
end
