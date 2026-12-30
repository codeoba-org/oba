# POST /password/forgot
access :guest
limit 20, per: 300, by: :ip
limit 3, per: 300, by: :email

input do
  string :email, required: true, max: 200, format: Oba::EMAIL
end

# The job looks for the user, so the answer is the same whether or not there is one.
run do
  SendReset.later(input.email)
  redirect "/login", notice: "If this email has an account, we sent it a link."
end
