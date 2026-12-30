require_relative "helper"

# Needs an S3 server: S3_TEST_URL="s3://KEY:SECRET@127.0.0.1:9000/oba-test?region=us-east-1&insecure=true"
class S3Test < Minitest::Test
  def test_files
    skip "S3_TEST_URL is not set" unless ENV["S3_TEST_URL"]
    store = Oba::Storage.open(ENV["S3_TEST_URL"])
    client, bucket = store.instance_variable_get(:@client), store.instance_variable_get(:@bucket)
    client.create_bucket(bucket:) unless client.list_buckets.buckets.any? { it.name == bucket }
    store.put("a/hello.html", "<b>hi</b>", type: "text/html")
    assert_equal "<b>hi</b>", store.get("a/hello.html")
    assert store.exists?("a/hello.html")
    assert_equal ["a/hello.html"], store.list("a/")
    answer = Net::HTTP.get_response(URI(store.url("a/hello.html")))
    assert_equal ["200", "attachment"], [answer.code, answer["content-disposition"]]
    refute_equal "200", Net::HTTP.get_response(URI(store.url("a/hello.html").split("?").first)).code
    store.delete("a/hello.html")
    assert_nil store.get("a/hello.html")
    refute store.exists?("a/hello.html")
  end
end

class SMTPTest < Oba::Test
  # Speaks just enough SMTP to receive one email.
  def test_an_email_is_really_sent
    server = TCPServer.new("127.0.0.1", 0)
    received = +""
    thread = Thread.new do
      client = server.accept
      client.write "220 test\r\n"
      while (line = client.gets)
        received << line
        case line
        when /\ADATA/
          client.write "354 go\r\n"
          received << line until (line = client.gets) == ".\r\n"
          client.write "250 ok\r\n"
        when /\AQUIT/ then client.write("221 bye\r\n"); break
        else client.write "250 ok\r\n"
        end
      end
      client.close
    end
    settings = Oba.settings
    settings.define_singleton_method(:smtp_url) { "smtp://127.0.0.1:#{server.addr[1]}" }
    message = Oba::Mail::Message.new(to: "a@example.com", from: "b@example.com", subject: "Hello", html: "<p>Hi</p>", text: "Hi")
    Oba::Mail.send(:send_with_smtp, Oba::Mail.send(:build, message))
    thread.join(5)
    assert_includes received, "RCPT TO:<a@example.com>"
    assert_includes received, "Subject: Hello"
    assert_includes received, "multipart/alternative"
  ensure
    settings&.define_singleton_method(:smtp_url) { nil }
    server&.close
  end
end
