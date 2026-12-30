# POST /signup
access :guest
limit 10, per: 3600, by: :ip

input do
  string :email, required: true, max: 200, format: Oba::EMAIL
  string :password, required: true, min: 10, max: 72
end

run do
  invalid :password, "This password is too long" if input.password.bytesize > Oba::Auth::MAX_PASSWORD_BYTES

  user = create_user
  SendVerification.later(user.id)
  login user
  redirect return_path("/notes"), notice: "Welcome! We sent you an email to verify your address."
end

def create_user
  User.create!(email: Oba::Auth.normalize(input.email), password_hash: Oba::Auth.hash_password(input.password))
rescue ActiveRecord::RecordNotUnique
  invalid :email, "This email already has an account"
end
