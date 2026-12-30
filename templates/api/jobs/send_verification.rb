class SendVerification < Oba::Job
  def call(user_id)
    user = User.find_by(id: user_id)
    return if user.nil? || user.verified?

    code = Oba::Auth.create_token(:verify, email: user.email, user:)
    send_mail "verify", to: user.email, subject: "Verify your email for #{site.name}", code: code
  end
end
