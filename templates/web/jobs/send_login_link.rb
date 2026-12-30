class SendLoginLink < Oba::Job
  def call(email)
    token = Oba::Auth.create_token(:login, email:)
    send_mail "login_link", to: email, subject: "Log in to #{site.name}", link: url("/login/link/#{token}")
  end
end
