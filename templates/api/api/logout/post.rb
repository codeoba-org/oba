# POST /api/logout
# Ends the token of this request.
run do
  Oba::Auth.end_api_token(request)
end
