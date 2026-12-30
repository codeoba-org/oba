# POST /login/magic
access :guest
limit 20, per: 300, by: :ip
limit 3, per: 300, by: :email

input do
  string :email, required: true, max: 200, format: Oba::EMAIL
end

run do
  SendLoginLink.later(input.email)
  redirect "/login", notice: "Check your email. We sent you a link that works for 15 minutes."
end
