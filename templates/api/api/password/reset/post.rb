# POST /api/password/reset
# The code comes by email from /api/password/forgot.
access :public
limit 20, per: 300, by: :ip

input do
  string :code, required: true
  string :password, required: true, min: 10, max: 72
end

show token: :string

run do
  invalid :password, "This password is too long" if input.password.bytesize > Oba::Auth::MAX_PASSWORD_BYTES

  user = Oba::Auth.reset_password(input.code, input.password)
  invalid :code, "This code no longer works" if user.nil?

  Oba::Auth.end_api_tokens(user) # logs out every device
  { token: user.new_token }
end
