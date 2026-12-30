# GET /password/reset/:token
access :public
search false

show token: :string, works: :boolean

load do
  { token: params.token, works: Oba::Auth.peek_token(:reset, params.token).present? }
end
