require "net/http"

# Asks GitHub for the number of stars, so that no visitor waits for it. The header shows the last answer.
class CountStars < Oba::Job
  REPOSITORY = "codeoba-org/oba"
  KEY = "github_stars"

  # Nil until GitHub has answered once.
  def self.latest = Oba.cache.get(KEY)

  def call
    # Kept for a week, so the number survives when GitHub can't be reached for a while.
    Oba.cache.set(KEY, fetch, expires_in: 7 * 24 * 60 * 60)
  rescue SocketError, SystemCallError, IOError, Timeout::Error, OpenSSL::SSL::SSLError, Net::ProtocolError, JSON::ParserError, KeyError => e
    # The next run is soon, so this one isn't tried again.
    Oba.log.warn("GitHub did not tell the number of stars", error: e.message)
  end

  private

  def fetch
    uri = URI("https://api.github.com/repos/#{REPOSITORY}")
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 5) do |http|
      http.get(uri.path, "accept" => "application/vnd.github+json", "user-agent" => "oba-site")
    end
    response.value # raises unless the answer is a success
    JSON.parse(response.body).fetch("stargazers_count")
  end
end
