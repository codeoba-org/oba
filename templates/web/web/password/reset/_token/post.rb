# POST /password/reset/:token
access :public

input do
  string :password, required: true, min: 10, max: 72
end

run do
  invalid :password, "This password is too long" if input.password.bytesize > Oba::Auth::MAX_PASSWORD_BYTES

  user = Oba::Auth.reset_password(params.token, input.password)
  redirect "/password/forgot", alert: "This link no longer works" if user.nil?

  login user
  redirect "/notes", notice: "Your password is changed. You are logged out everywhere else."
end
