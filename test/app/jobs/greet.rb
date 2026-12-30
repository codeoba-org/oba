class Greet < Oba::Job
  def call(name) = send_mail("hello", to: "a@example.com", subject: "Hello", name:, link: url("/x"))
end
