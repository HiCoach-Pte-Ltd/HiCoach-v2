require "net/http"

module Rain
  # NEA's weather feeds on data.gov.sg (api-open.data.gov.sg/v2/real-time/api, read 9 Dec 2026),
  # free under the Singapore Open Data Licence. Three feeds, each returned as the payload its
  # WeatherFeed row keeps:
  #   rainfall                 the rain at each of about 90 stations, every 5 minutes
  #   two-hr-forecast          words for each of 47 areas, for the next 2 hours
  #   twenty-four-hr-forecast  words for north, south, east, west and central, in blocks of hours
  # No key is needed; with one (x-api-key) data.gov.sg allows more requests.
  class Nea
    BASE = "https://api-open.data.gov.sg".freeze

    # http: what sends a request and returns the response (tests pass their own).
    def initialize(api_key: nil, http: nil)
      @api_key = api_key
      @http = http || method(:send_request)
    end

    # The newest reading, or with date: every reading of that day so far, newest first (as much of
    # it as NEA sends at once). A reading keeps only the stations where rain fell.
    def rainfall(date: nil)
      data = get("rainfall", date && { date: date.iso8601 })
      stations = Array(data["stations"]).each_with_object({}) do |station, out|
        latitude, longitude = station.dig("location", "latitude"), station.dig("location", "longitude")
        out[station["id"]] = [ latitude, longitude ] if station["id"].present? && latitude.is_a?(Numeric) && longitude.is_a?(Numeric)
      end
      { "stations" => stations, "readings" => Array(data["readings"]).filter_map { reading(_1) } }
    end

    def two_hour
      data = get("two-hr-forecast")
      item = Array(data["items"]).first
      from, to = time(item&.dig("valid_period", "start")), time(item&.dig("valid_period", "end"))
      raise Unavailable, "NEA's 2-hour forecast had no forecast in it" unless from && to

      words = Array(item["forecasts"]).to_h { [ _1["area"], _1["forecast"] ] }
      areas = Array(data["area_metadata"]).filter_map do |area|
        latitude, longitude = area.dig("label_location", "latitude"), area.dig("label_location", "longitude")
        next unless words[area["name"]].present? && latitude.is_a?(Numeric) && longitude.is_a?(Numeric)

        { "name" => area["name"], "latitude" => latitude, "longitude" => longitude, "words" => words[area["name"]] }
      end
      { "from" => from.iso8601, "to" => to.iso8601, "areas" => areas }
    end

    def twenty_four_hour
      record = Array(get("twenty-four-hr-forecast")["records"]).first
      periods = Array(record&.dig("periods")).filter_map do |period|
        from, to = time(period.dig("timePeriod", "start")), time(period.dig("timePeriod", "end"))
        regions = (period["regions"] || {}).transform_values { _1.is_a?(Hash) ? _1["text"] : nil }.compact
        { "from" => from.iso8601, "to" => to.iso8601, "regions" => regions } if from && to && regions.any?
      end
      raise Unavailable, "NEA's 24-hour forecast had no forecast in it" if periods.empty?

      { "periods" => periods }
    end

    private

    def reading(reading)
      at = time(reading["timestamp"])
      return nil unless at

      wet = Array(reading["data"]).each_with_object({}) do |station, out|
        out[station["stationId"]] = station["value"] if station["value"].is_a?(Numeric) && station["value"].positive?
      end
      { "at" => at.iso8601, "wet" => wet }
    end

    def time(text)
      Time.zone.iso8601(text.to_s)
    rescue ArgumentError
      nil
    end

    def get(feed, query = nil)
      request = Net::HTTP::Get.new(URI("#{BASE}/v2/real-time/api/#{feed}#{"?#{query.to_query}" if query}"))
      request["x-api-key"] = @api_key if @api_key
      response = @http.call(request)
      raise Unavailable, "NEA answered #{response.code} for #{feed}" unless response.is_a?(Net::HTTPSuccess)

      data = JSON.parse(response.body.presence || "{}")
      data = data["data"] if data.is_a?(Hash)
      raise Unavailable, "NEA answered without data for #{feed}" unless data.is_a?(Hash)

      data
    rescue JSON::ParserError
      raise Unavailable, "NEA answered with something unreadable for #{feed}"
    end

    def send_request(request)
      uri = request.uri
      Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 3, read_timeout: 8) { _1.request(request) }
    rescue Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError, EOFError => e
      raise Unavailable, "NEA couldn't be reached (#{e.class})"
    end
  end
end
