# POST /api/login
access :public
limit 20, per: 300, by: :ip
limit 5, per: 300, by: :email

input do
  string :email, required: true
  string :password, required: true
end

show token: :string

run do
  user = Oba::Auth.check(input.email, input.password)
  # The same message for both cases, so nobody can find out who has an account.
  invalid :password, "The email or password is wrong" if user.nil?

  { token: user.new_token }
end
