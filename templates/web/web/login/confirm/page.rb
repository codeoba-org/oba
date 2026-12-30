# GET /login/confirm
# Pages with `access :recent` send people here if their login is more than 15 minutes old.
access :user

show has_password: :boolean

load do
  { has_password: current_user.password_hash.present? }
end
