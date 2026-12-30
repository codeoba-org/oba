# GET /pricing
access :public

show subscribed: :boolean

load do
  { subscribed: current_user.present? && Oba::Stripe.subscribed?(current_user) }
end
