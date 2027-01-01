# GET /api/billing
# What the user pays for now. Every value is null without a subscription.
show plan: :string?, renews_at: :time?, ends_at: :time?

run do
  subscription = Oba::Payments.subscription(current_user)
  { plan: subscription&.plan, renews_at: subscription&.renews_at, ends_at: subscription&.ends_at }
end
