# GET /login/:provider
# Sends people to Google, GitHub or another service from the `login` line in app.rb.
access :public

run do
  redirect Oba::Login.start(params.provider, request), away: true
rescue Oba::Login::Failed => error
  redirect "/login", alert: error.message
end
