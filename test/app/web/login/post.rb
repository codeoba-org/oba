access :guest
limit 3, per: 60, by: :email
input { string :email, required: true; string :password, required: true }

run do
  user = Oba::Auth.check(input.email, input.password) || invalid(:password, "Wrong")
  login user
  redirect return_path("/notes")
end
