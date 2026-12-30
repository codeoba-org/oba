require_relative "helper"
require "socket"
require "websocket/driver"

# Uses a real server, because these connections stay open.
class LiveTest < Minitest::Test
  PORT = serve(Oba.app!)

  class Browser
    attr_reader :url, :messages, :code

    def initialize(origin: "http://127.0.0.1:#{PORT}")
      @url = "ws://127.0.0.1:#{PORT}/chat"
      @socket = TCPSocket.new("127.0.0.1", PORT)
      @messages = []
      @driver = WebSocket::Driver.client(self)
      @driver.set_header("Origin", origin)
      @driver.on(:message) { @messages << JSON.parse(it.data) }
      @driver.on(:close) { @code ||= it.code }
      @driver.on(:error) { @code = :refused }
      @driver.start
    end

    def write(text)
      @socket.write(text)
    rescue SystemCallError
      nil # the server closed first
    end

    def send(data) = @driver.text(data.is_a?(String) ? data : JSON.generate(data))
    def close = @socket.close

    def read_until(seconds = 3)
      ends = Time.now + seconds
      until yield || Time.now > ends
        next unless @socket.wait_readable(0.05)
        @driver.parse(@socket.readpartial(9999))
      end
    rescue EOFError
      @code ||= :closed
    end
  end

  def listen(room)
    socket = TCPSocket.new("127.0.0.1", PORT)
    socket.write("GET /live?room=#{room} HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n")
    read(socket, "\n:\n\n")
    socket
  end

  def read(socket, wanted, seconds = 3)
    text = +""
    ends = Time.now + seconds
    text << (socket.wait_readable(0.05) ? socket.readpartial(9999) : "") until text.include?(wanted) || Time.now > ends
    text
  end

  def test_messages_reach_only_their_channel
    a, b = listen("a"), listen("b")
    Oba::Live.publish("room:a", { text: "line\nbreak" })
    assert_includes read(a, "\n\n"), %(data: {"text":"line\\nbreak"})
    assert_empty read(b, "\n\n", 0.4)
    [a, b].each(&:close)
  end

  def test_messages_of_other_processes_arrive_once
    a = listen("c")
    if Oba.settings.redis_url
      Oba::Redis.new_connection.publish("oba:live", '["room:c", "{\\"n\\":1}"]')
    else
      Oba::Database::LiveMessage.create!(channel: "room:c", data: '{"n":1}')
    end
    Oba::Live.publish("room:c", { n: 2 })
    text = read(a, '"n":1', 2)
    text << read(a, "never", 0.8)
    assert_equal 1, text.scan('{"n":1}').size
    assert_equal 1, text.scan('{"n":2}').size
    a.close
  end

  def test_many_open_connections_dont_block_other_requests
    sockets = Array.new(60) { listen("many") }
    from = Time.now
    assert_equal "200", Net::HTTP.get_response("127.0.0.1", "/up", PORT).code
    assert_operator Time.now - from, :<, 1
    Oba::Live.publish("room:many", { hi: true })
    sockets.each { assert_includes read(it, "\n\n"), "hi" }
    sockets.each(&:close)
    ends = Time.now + 3
    sleep 0.05 while Oba::Live.hub.size.positive? && Time.now < ends
    assert_equal 0, Oba::Live.hub.size, "closed connections must be forgotten"
  end

  def test_a_missing_parameter_is_404 = assert_equal("404", Net::HTTP.get_response("127.0.0.1", "/live", PORT).code)

  def test_websocket_messages
    a, b = Browser.new, Browser.new
    sleep 0.2
    a.send({ text: "hi" })
    [a, b].each { |browser| browser.read_until { browser.messages.any? }; assert_equal [{ "said" => "hi" }], browser.messages }
    b.send({ private: true })
    b.read_until { b.messages.size == 2 }
    assert_equal({ "only" => "you" }, b.messages.last)
    a.read_until(0.3) { a.messages.size == 2 }
    assert_equal 1, a.messages.size
    a.send("not json")
    a.read_until { a.code }
    assert_equal 1003, a.code
    b.send(JSON.generate(text: "x" * 70_000))
    b.read_until { b.code }
    assert_equal 1009, b.code
  end

  def test_other_sites_cant_open_a_websocket
    browser = Browser.new(origin: "https://evil.example")
    browser.read_until { browser.code }
    assert_equal :refused, browser.code
  end

  def stream(word)
    body = JSON.generate(word:)
    socket = TCPSocket.new("127.0.0.1", PORT)
    socket.write("POST /stream HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Type: application/json\r\nContent-Length: #{body.bytesize}\r\n\r\n#{body}")
    socket
  end

  def test_a_stream_sends_pieces_at_once_and_hides_errors
    from = Time.now
    socket = stream("hi")
    assert_includes read(socket, "hi"), '{"text":"hi"}'
    assert_operator Time.now - from, :<, 0.25, "the first piece must not wait for the end"
    assert_includes read(socket, "finish"), "complete"
    broken = read(stream("break"), "error")
    refute_includes broken, "secret detail"
    assert_includes broken, '{"error":'
  end

  def test_streams_leave_threads_for_other_requests
    sockets = Array.new(5) { stream("x") }
    codes = sockets.map { read(it, "\r\n")[/ (\d+)/, 1] }
    assert_equal({ "200" => 3, "503" => 2 }, codes.tally)
    sleep 0.6
    assert_includes read(stream("x"), "\r\n"), "200", "finished streams make room again"
  end
end
