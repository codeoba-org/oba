# POST /account/password
access :recent

input do
  string :password, required: true, min: 10, max: 72
end

run do
  invalid :password, "This password is too long" if input.password.bytesize > Oba::Auth::MAX_PASSWORD_BYTES

  Oba::Auth.set_password(current_user, input.password)
  Oba::Auth.end_sessions(current_user, except: request.login_session)
  redirect "/account", notice: "Your password is changed. You are logged out everywhere else."
end
