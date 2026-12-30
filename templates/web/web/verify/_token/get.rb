# GET /verify/:token
# Needs login, so that only the person who made the account can verify it.
access :user

run do
  if Oba::Auth.verify_email(current_user, params.token)
    redirect "/verify", notice: "Thank you"
  else
    redirect "/verify", alert: "This link no longer works"
  end
end
