module Oba
  # Remembers slow results. Values are stored as JSON, so hashes come back with string keys.
  #   Oba.cache.fetch("stats", expires_in: 300) { slow_stats }
  class Cache
    def self.clean = Database::CachedValue.where(expires_at: ...Time.now).delete_all

    def initialize
      @loading = Hash.new { |hash, key| hash[key] = Mutex.new }
      @lock = Mutex.new
      @memory = {}
    end

    # Returns the stored value, or runs the block and stores its result. If several requests in one
    # process ask at once, only one runs the block.
    def fetch(key, expires_in: 3600)
      found, value = read(key)
      return value if found
      mutex = @lock.synchronize { @loading[key] }
      mutex.synchronize do
        found, value = read(key)
        next value if found
        set(key, yield, expires_in:)
      end
    ensure
      @lock.synchronize { @loading.delete(key) unless @loading.key?(key) && @loading[key].locked? }
    end

    def get(key) = read(key).last

    def set(key, value, expires_in: 3600)
      text = ::JSON.generate(value)
      ends = Time.now + expires_in
      case store
      when :redis then expires_in.positive? ? Redis.client.call("SET", "oba:cache:#{key}", text, "EX", expires_in.ceil) : delete(key)
      when :database
        Database::CachedValue.upsert({ key:, value: text, expires_at: ends })
      else @lock.synchronize { @memory[key] = [text, ends] }
      end
      ::JSON.parse(text)
    end

    def delete(key)
      case store
      when :redis then Redis.client.call("DEL", "oba:cache:#{key}")
      when :database then Database::CachedValue.where(key:).delete_all
      else @lock.synchronize { @memory.delete(key) }
      end
      nil
    end

    private

    def store
      return :redis if Oba.settings.redis_url
      Oba.app!.db? ? :database : :memory
    end

    # [found, value], because nil and false are values too.
    def read(key)
      text = case store
      when :redis then Redis.client.call("GET", "oba:cache:#{key}")
      when :database then Database::CachedValue.where(key:, expires_at: Time.now..).pick(:value)
      else @lock.synchronize { @memory[key] }.then { |text, ends| text if ends && ends > Time.now }
      end
      text ? [true, ::JSON.parse(text)] : [false, nil]
    end
  end
end
