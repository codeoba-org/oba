class SendReset < Oba::Job
  def call(email)
    user = User.find_by(email: Oba::Auth.normalize(email))
    return if user.nil?

    token = Oba::Auth.create_token(:reset, email: user.email, user:)
    send_mail "reset_password", to: user.email, subject: "Choose a new password for #{site.name}", link: url("/password/reset/#{token}")
  end
end
