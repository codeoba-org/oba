module Oba
  # Counts attempts in a time window. Stored in the database or Redis, so all processes share the counts.
  module RateLimit
    @memory = {}
    @lock = Mutex.new

    class << self
      attr_accessor :on_in_tests

      # Counts one attempt. Returns the seconds to wait if there were too many, or nil.
      def hit(name, count, seconds)
        key = Digest::SHA256.hexdigest(name) # names can contain emails and addresses
        used, resets_at = store(key, seconds)
        used > count ? [resets_at - Time.now.to_i, 1].max : nil
      end

      def words(seconds)
        return "1 minute" if seconds.between?(50, 70)
        seconds < 60 ? "#{seconds} seconds" : "#{(seconds / 60.0).ceil} minutes"
      end

      def clean = Database::Limit.where(resets_at: ...Time.now.to_i).delete_all

      private

      def store(key, seconds)
        return redis(key, seconds) if Oba.settings.redis_url
        return memory(key, seconds) unless Oba.app!.db?
        now = Time.now.to_i
        # One statement, so that two requests at the same moment are both counted. A finished window starts again.
        old = "oba_limits.resets_at <= #{now}"
        Database::Limit.upsert({ key:, count: 1, resets_at: now + seconds }, on_duplicate: Arel.sql(
          "count = CASE WHEN #{old} THEN 1 ELSE oba_limits.count + 1 END, " \
          "resets_at = CASE WHEN #{old} THEN excluded.resets_at ELSE oba_limits.resets_at END"
        ))
        Database::Limit.where(key:).pick(:count, :resets_at)
      end

      def redis(key, seconds)
        used, _, left = Redis.client.multi do |r|
          r.incr("oba:limit:#{key}")
          r.expire("oba:limit:#{key}", seconds, nx: true)
          r.ttl("oba:limit:#{key}")
        end
        [used, Time.now.to_i + left]
      end

      def memory(key, seconds)
        @lock.synchronize do
          @memory.delete_if { |_, (_, resets_at)| resets_at <= Time.now.to_i } if @memory.size > 10_000
          used, resets_at = @memory[key]
          used, resets_at = 0, Time.now.to_i + seconds if resets_at.nil? || resets_at <= Time.now.to_i
          @memory[key] = [used + 1, resets_at]
        end
      end
    end
  end
end
