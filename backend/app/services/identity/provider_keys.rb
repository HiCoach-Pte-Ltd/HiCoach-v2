require "net/http"

module Identity
  # Google's or Apple's public keys, asked for as somebody signs in. They wait for it, and so does one of the few pages the
  # server can work on at once, so a slow answer is given up after some seconds. For a few more seconds nobody waits for
  # it again.
  module ProviderKeys
    FAILED_FOR = 10.seconds

    # The key set (JSON). Raises ProviderUnavailable.
    def self.fetch(provider, url)
      failed = "identity/#{provider}_keys_failed"
      raise ProviderUnavailable, "#{provider}'s keys couldn't be read a moment ago" if Rails.cache.exist?(failed)

      begin
        read(url).tap { Outage.over("#{provider}_keys") }
      rescue ProviderUnavailable => e
        Rails.cache.write(failed, true, expires_in: FAILED_FOR)
        Outage.failed("#{provider}_keys", e, after: 10.minutes,
                      what_it_means: "Nobody can sign in with #{provider}: its keys can't be read. An email and password still work")
        raise
      end
    end

    def self.read(url)
      uri = URI(url)
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 3, read_timeout: 5, max_retries: 0) { _1.get(uri.request_uri) }
      raise ProviderUnavailable, "the keys returned #{response.code}" unless response.is_a?(Net::HTTPSuccess)

      JSON.parse(response.body)
    rescue SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, EOFError, JSON::ParserError => e
      raise ProviderUnavailable, "#{e.class}: #{e.message}"
    end
    private_class_method :read
  end
end
