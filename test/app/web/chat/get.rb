kind :socket
access :public

listen { "chat" }

receive do |data|
  next send_message({ only: "you" }) if data["private"]
  publish "chat", { said: data["text"] }
end
