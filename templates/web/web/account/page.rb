# GET /account
access :user

show email: :string, verified: :boolean, has_password: :boolean

load do
  { email: current_user.email, verified: current_user.verified?, has_password: current_user.password_hash.present? }
end
