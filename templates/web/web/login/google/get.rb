# GET /login/google
access :public

run do
  redirect Oba::Google.start(request), away: true
end
