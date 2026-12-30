# POST /login/link/:token
access :public

run do
  link = Oba::Auth.use_token(:login, params.token)
  redirect "/login", alert: "This link no longer works. Please get a new one." if link.nil?

  login Oba::Auth.user_for_proven_email(link.email)
  redirect return_path("/notes")
end
