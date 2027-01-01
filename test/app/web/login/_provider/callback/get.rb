# GET /login/:provider/callback
# The service sends people back here.
access :public

run do
  login Oba::Login.finish(params.provider, request)
  redirect return_path("/notes")
rescue Oba::Login::Failed => error
  redirect "/login", alert: error.message
end
