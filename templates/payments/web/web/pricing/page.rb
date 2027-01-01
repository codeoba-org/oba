# GET /pricing
access :public

show subscribed: :boolean

load do
  { subscribed: current_user.present? && Oba::Payments.subscribed?(current_user) }
end
