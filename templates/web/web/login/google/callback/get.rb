# GET /login/google/callback
access :public

run do
  login Oba::Google.finish(request)
  redirect return_path("/notes")
rescue Oba::Google::Failed => error
  redirect "/login", alert: error.message
end
