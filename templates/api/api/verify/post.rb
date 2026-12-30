# POST /api/verify
# The code comes by email after signup.
limit 10, per: 300, by: :user

input do
  string :code, required: true
end

run do
  invalid :code, "This code no longer works" unless Oba::Auth.verify_email(current_user, input.code)
end
