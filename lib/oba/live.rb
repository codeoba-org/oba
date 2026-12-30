require "nio"
require "concurrent"

module Oba
  # Sends messages to open browsers.
  #   Oba::Live.publish("notes:#{user.id}", { text: "New note" })
  #
  # One background thread per process holds every open connection, so they don't use up Puma's threads.
  module Live
    KEEP = 60 # seconds that a message waits in the database for other processes

    class << self
      def publish(channel, data)
        text = ::JSON.generate(data)
        # Inside a transaction, the message waits until the change is saved.
        if Oba.settings.redis_url
          send_it = -> { Redis.client.publish("oba:live", ::JSON.generate([channel, text])) }
          Oba.app!.db? ? ActiveRecord.after_all_transactions_commit(&send_it) : send_it.call
        elsif Oba.app!.db?
          id = Database::LiveMessage.create!(channel:, data: text).id
          # This process doesn't need to wait for its own message to come back.
          ActiveRecord.after_all_transactions_commit { @hub&.deliver(channel, text, id:) }
        else
          @hub&.deliver(channel, text)
        end
        nil
      end

      def hub = LOCK.synchronize { @hub ||= Hub.new }
      def clean = Database::LiveMessage.where(created_at: ...Time.now - KEEP).delete_all
    end

    LOCK = Mutex.new

    # An open connection. Only the hub's thread touches the socket.
    class Connection
      MAX_WAITING = 1024 * 1024
      LIFETIME = 30 * 60 # then the browser connects again, and access is checked again

      attr_reader :socket, :channels, :ends_at

      def initialize(socket, channels)
        @socket = socket
        @channels = channels
        @waiting = +"".b
        @ends_at = Time.now + LIFETIME
      end

      def add(bytes) = @waiting << bytes
      def waiting? = !@waiting.empty?
      def too_slow? = @waiting.bytesize > MAX_WAITING
      def message(text) = add("data: #{text}\n\n")
      def ping = add(":\n\n")
      def received(_bytes) = nil # an SSE client has nothing to say
      def closed = nil
      def finished? = false

      def flush
        until @waiting.empty?
          sent = @socket.write_nonblock(@waiting, exception: false)
          return if sent == :wait_writable
          @waiting = @waiting.byteslice(sent..)
        end
      end
    end

    class Hub
      PING = 15

      def initialize
        @selector = NIO::Selector.new
        @tasks = Queue.new
        @connections = {}
        @seen = {}
        @thread = Thread.new { run }
        @source = Thread.new { Oba.settings.redis_url ? listen_to_redis : (watch_database if Oba.app!.db?) }
      end

      def size = @connections.size
      def add(connection) = later { open(connection) }

      # Runs a block on the hub's thread.
      def later(&task)
        @tasks << task
        @selector.wakeup
      end

      def deliver(channel, text, id: nil)
        later do
          next if id && @seen.key?(id)
          @seen[id] = Time.now if id
          @connections.each_key { |c| c.message(text) && watch(c) if c.channels.include?(channel) }
        end
      end

      def watch(connection)
        monitor = @connections[connection] or return
        monitor.interests = connection.waiting? ? :rw : :r
      end

      def close(connection)
        monitor = @connections.delete(connection) or return
        monitor.close
        connection.socket.close
        connection.closed
      rescue IOError, SystemCallError
        nil
      end

      private

      def run
        last_ping = Time.now
        loop do
          @selector.select(1) { |monitor| serve(monitor) }
          @tasks.pop.call until @tasks.empty?
          next if Time.now - last_ping < PING
          last_ping = Time.now
          @connections.keys.each do |c|
            next close(c) if Time.now > c.ends_at
            c.ping
            watch(c)
          end
          @seen.delete_if { |_, time| time < Time.now - KEEP * 2 }
        rescue => e
          Oba.log.exception(e)
        end
      end

      def open(connection)
        connection.socket.setsockopt(Socket::IPPROTO_TCP, Socket::TCP_NODELAY, 1) if connection.socket.is_a?(TCPSocket)
        @connections[connection] = @selector.register(connection.socket, connection.waiting? ? :rw : :r).tap { it.value = connection }
      rescue IOError, SystemCallError
        nil
      end

      def serve(monitor)
        connection = monitor.value
        if monitor.readable?
          bytes = connection.socket.read_nonblock(16_384, exception: false)
          return close(connection) if bytes.nil?
          connection.received(bytes) unless bytes == :wait_readable
        end
        connection.flush if connection.waiting?
        return close(connection) if connection.too_slow? || (connection.finished? && !connection.waiting?)
        watch(connection)
      rescue IOError, SystemCallError
        close(connection)
      end

      # Messages from other processes. Ids can become visible out of order, so it looks back a little
      # and skips the ones it has already delivered.
      def watch_database
        last = nil
        cleaned = Time.now
        loop do
          last ||= Database::LiveMessage.maximum(:id) || 0
          sleep 0.25
          next if @connections.empty?
          Database::LiveMessage.where(id: last - 200.., created_at: Time.now - KEEP..).order(:id).each do |row|
            deliver(row[:channel], row[:data], id: row[:id])
            last = [last, row[:id]].max
          end
          if Time.now - cleaned > KEEP
            Live.clean
            cleaned = Time.now
          end
        rescue ActiveRecord::ActiveRecordError => e
          Oba.log.error("live updates can't reach the database", error: e.message)
          sleep 2
        end
      end

      def listen_to_redis
        Redis.new_connection.subscribe("oba:live") do |on|
          on.message { |_, message| deliver(*::JSON.parse(message)) }
        end
      rescue ::Redis::BaseError => e
        Oba.log.error("live updates can't reach Redis", error: e.message)
        sleep 2
        retry
      end
    end
  end

  # Keeps a browser connected. `listen` returns the channel, or several.
  #
  #   # web/notes/live/get.rb, opened in Svelte with live("/notes/live", (message) => ...)
  #   kind :live
  #   listen { "notes:#{current_user.id}" }
  class LiveStream < Endpoint
    blocks :listen

    private

    def answer
      channels = Array(listen)
      # Puma sends the headers, then gives us the socket and is free for other requests.
      body = proc do |socket|
        connection = Live::Connection.new(socket.respond_to?(:to_io) ? socket.to_io : socket, channels)
        connection.add(":\n\n")
        Live.hub.add(connection)
      end
      [200, { "content-type" => "text/event-stream", "cache-control" => "no-store", "x-accel-buffering" => "no", "connection" => "close" }, body]
    end
  end
end
