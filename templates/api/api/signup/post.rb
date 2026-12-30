# POST /api/signup
access :public
status 201
limit 10, per: 3600, by: :ip

input do
  string :email, required: true, max: 200, format: Oba::EMAIL
  string :password, required: true, min: 10, max: 72
end

show token: :string

run do
  invalid :password, "This password is too long" if input.password.bytesize > Oba::Auth::MAX_PASSWORD_BYTES

  user = create_user
  SendVerification.later(user.id)
  { token: user.new_token }
end

def create_user
  User.create!(email: input.email, password_hash: Oba::Auth.hash_password(input.password))
rescue ActiveRecord::RecordNotUnique
  invalid :email, "This email already has an account"
end
