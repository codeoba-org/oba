kind :stream
access :public
input { string :word, required: true }

run do
  event_stream do |send|
    send.({ text: input.word })
    sleep 0.3
    raise "secret detail" if input.word == "break"
    send.({ finish: "complete" })
  end
end
