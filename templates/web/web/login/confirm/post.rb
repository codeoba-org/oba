# POST /login/confirm
access :user
limit 5, per: 300, by: :user

input do
  string :password, required: true
end

run do
  invalid :password, "The password is wrong" unless Oba::Auth.password?(current_user, input.password)

  Oba::Auth.confirm(request)
  redirect return_path("/notes")
end
