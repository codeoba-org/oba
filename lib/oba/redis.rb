begin
  require "redis"
rescue LoadError
  raise Oba::SetupError.new("REDIS_URL is set, but the redis gem is missing", hint: "Run: bundle add redis")
end

module Oba
  # Shares cache, rate limits and live updates between several servers.
  module Redis
    def self.client = @client ||= ::Redis.new(url: Oba.settings.redis_url, timeout: 2)
    def self.new_connection = ::Redis.new(url: Oba.settings.redis_url, timeout: 2)
  end
end
