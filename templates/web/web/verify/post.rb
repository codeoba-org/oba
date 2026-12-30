# POST /verify
access :user
limit 3, per: 300, by: :user

run do
  SendVerification.later(current_user.id)
  redirect "/verify", notice: "We sent you a new link"
end
