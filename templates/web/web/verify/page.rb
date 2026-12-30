# GET /verify
# Pages with `access :verified` send people here until they open the link in their email.
access :user

show email: :string, verified: :boolean

load do
  { email: current_user.email, verified: current_user.verified? }
end
