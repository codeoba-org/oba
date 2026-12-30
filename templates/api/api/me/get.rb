# GET /api/me
show user: [:id, :email, :created_at, verified: :boolean]

run do
  { user: current_user }
end
