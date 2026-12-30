# If your app can open links, send one with the code in it instead: https://your-app.com/reset?code=...
class SendReset < Oba::Job
  def call(email)
    user = User.find_by(email:)
    return if user.nil?

    code = Oba::Auth.create_token(:reset, email: user.email, user:)
    send_mail "reset_password", to: user.email, subject: "Choose a new password for #{site.name}", code: code
  end
end
