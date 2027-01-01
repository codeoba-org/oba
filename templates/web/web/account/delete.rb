# DELETE /account
# Asks for the login again if it is older than 15 minutes.
access :recent

# The user's notes, logins and tokens are deleted too. With payments, call Oba::Payments.cancel(user) first.
run do
  user = current_user
  logout
  user.destroy!
  redirect "/", notice: "Your account is deleted"
end
