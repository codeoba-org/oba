begin
  require "websocket/driver"
rescue LoadError
  raise Oba::SetupError.new("WebSockets need one more gem", hint: "Run: bundle add websocket-driver")
end

module Oba
  # A two-way connection, for chats, games and shared editing. For one-way updates, LiveStream is simpler.
  #
  #   # web/rooms/_id/socket/get.rb, opened in Svelte with socket("/rooms/5/socket", (message) => ...)
  #   kind :socket
  #   listen { "room:#{params.id}" }                  # the channels to listen to
  #   receive { |data| publish("room:#{params.id}", { text: data["text"] }) }
  class WebSocket < Endpoint
    MAX_MESSAGE = 64 * 1024
    MAX_QUEUED = 100
    POOL = Concurrent::ThreadPoolExecutor.new(min_threads: 0, max_threads: 5, max_queue: 0)

    # `receive` runs for every message from the browser, in order.
    blocks :listen, :receive
    def receive(_data) = nil

    private

    def publish(channel, data) = Live.publish(channel, data)

    # Sends to this browser only.
    def send_message(data) = Live.hub.then { |hub| hub.later { @connection.message(::JSON.generate(data)); hub.watch(@connection) } }

    def answer
      raise HTTPError.new(426, "This address is for WebSockets", headers: { "upgrade" => "websocket" }) unless ::WebSocket::Driver.websocket?(request.env)
      check_origin!
      channels = Array(listen)
      raise HTTPError.new(500) unless request.env["rack.hijack"]
      request.env["rack.hijack"].call
      io = request.env["rack.hijack_io"]
      @connection = Connection.new(io, channels, request.env, self)
      Live.hub.add(@connection)
      [-1, {}, []] # the socket is ours now, so Puma sends nothing
    end

    # Browsers open WebSockets from any site and send cookies along, so the page's address must match.
    def check_origin!
      origin = request.env["HTTP_ORIGIN"].to_s
      raise HTTPError.new(403) unless origin == Oba.site.url || origin.sub(%r{\Ahttps?://}, "") == request.env["HTTP_HOST"]
    end

    # Speaks the WebSocket protocol for one browser. The hub moves the bytes.
    class Connection < Live::Connection
      attr_reader :env

      def initialize(socket, channels, env, handler)
        super(socket, channels)
        @env = env
        @handler = handler
        @work = Concurrent::SerializedExecutionDelegator.new(POOL)
        @queued = Concurrent::AtomicFixnum.new
        @driver = ::WebSocket::Driver.rack(self, max_length: MAX_MESSAGE)
        @driver.on(:message) { |event| run(event.data) }
        @driver.on(:close) { @finished = true }
        @driver.start
      end

      # The driver calls these two to learn the address and to send bytes.
      def url = "#{Oba.site.url.sub("http", "ws")}#{env["PATH_INFO"]}"
      def write(bytes) = add(bytes.b)

      def message(text) = @driver.text(text)
      def ping = @driver.ping
      def received(bytes) = @driver.parse(bytes)
      def finished? = @finished

      private

      def run(text)
        data = ::JSON.parse(text)
        return @driver.close("Too many messages", 1008) if @queued.increment > MAX_QUEUED
        @work.post do
          @handler.receive(data)
        rescue => e
          Oba.log.exception(e)
        ensure
          @queued.decrement
        end
      rescue ::JSON::ParserError
        @driver.close("Messages must be JSON", 1003)
      end
    end
  end
end
