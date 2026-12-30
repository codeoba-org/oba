# GET /login/link/:token
# Only shows a button. Some email programs open every link to check it, and would use it up.
access :public
search false

show token: :string, works: :boolean

load do
  { token: params.token, works: Oba::Auth.peek_token(:login, params.token).present? }
end
