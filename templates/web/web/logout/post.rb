# POST /logout
access :public

run do
  logout
  redirect "/", notice: "You are logged out"
end
