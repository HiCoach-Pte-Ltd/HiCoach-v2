require "net/http"

module Rain
  # OpenWeather's "5 day / 3 hour forecast" (openweathermap.org/forecast5, read 9 Dec 2026), on its
  # free plan: one request gives a place's chance of rain in 3-hour blocks.
  # OpenWeather takes the key only in the address (appid), so the address is never put in an error
  # message or a log.
  class OpenWeather
    BASE = "https://api.openweathermap.org".freeze
    # Two days of blocks: a lesson is asked about from 24 hours before it starts.
    BLOCKS = 16

    # http: what sends a request and returns the response (tests pass their own).
    def initialize(api_key:, http: nil)
      @api_key = api_key
      @http = http || method(:send_request)
    end

    # The position is rounded to about 100 metres: the forecast is no finer than that.
    def forecast(latitude, longitude)
      query = { lat: latitude.to_f.round(3), lon: longitude.to_f.round(3), cnt: BLOCKS, appid: @api_key }.to_query
      body = parse(@http.call(Net::HTTP::Get.new(URI("#{BASE}/data/2.5/forecast?#{query}"))))
      Array(body["list"]).filter_map { block(_1) }
    end

    private

    # "pop" is the chance of rain from 0 to 1; "dt" is the block's time in seconds since 1970.
    def block(entry)
      return nil unless entry.is_a?(Hash) && entry["dt"].is_a?(Integer) && entry["pop"].is_a?(Numeric)

      Block.new(at: Time.zone.at(entry["dt"]), chance: (entry["pop"].clamp(0, 1) * 100).round)
    end

    def parse(response)
      raise Unavailable, "OpenWeather answered #{response.code}" unless response.is_a?(Net::HTTPSuccess)

      body = JSON.parse(response.body.presence || "{}")
      raise Unavailable, "OpenWeather answered with something unreadable" unless body.is_a?(Hash)

      body
    rescue JSON::ParserError
      raise Unavailable, "OpenWeather answered with something unreadable"
    end

    def send_request(request)
      uri = request.uri
      Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 3, read_timeout: 6) { _1.request(request) }
    rescue Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError, EOFError => e
      raise Unavailable, "OpenWeather couldn't be reached (#{e.class})"
    end
  end
end
