require "net/http"

module Rain
  # NEA's weather feeds on data.gov.sg (api-open.data.gov.sg/v2/real-time/api, read 9 Dec 2026),
  # free under the Singapore Open Data Licence. Three feeds, each returned as the payload its
  # WeatherFeed row keeps:
  #   rainfall                 the rain at each of about 90 stations, every 5 minutes
  #   two-hr-forecast          words for each of 47 areas, for the next 2 hours
  #   twenty-four-hr-forecast  words for north, south, east, west and central, in blocks of hours
  # The two forecasts were read from 9 to 10 Dec 2026 and again from 12 Dec 2026, when they replaced
  # OpenWeather's percentage (Joshua). No key is needed; with one (x-api-key) data.gov.sg allows
  # more requests.
  class Nea
    BASE = "https://api-open.data.gov.sg".freeze

    # http: what sends a request and returns the response (tests pass their own).
    def initialize(api_key: nil, http: nil)
      @api_key = api_key
      @http = http || method(:send_request)
    end

    # The day's newest readings, as many as NEA sends at once (the last 2 hours, seen 11 Dec 2026).
    # The newest one starts with a few stations and gets the rest some minutes later. NEA's answer
    # without a date leaves that one out until it is complete, so it isn't used.
    def rainfall(date:)
      data = get("rainfall", date: date.iso8601)
      stations = Array(data["stations"]).each_with_object({}) do |station, out|
        station = hash(station)
        latitude, longitude = hash(station["location"]).values_at("latitude", "longitude")
        out[station["id"]] = [ latitude, longitude ] if station["id"].present? && latitude.is_a?(Numeric) && longitude.is_a?(Numeric)
      end
      { "stations" => stations, "readings" => Array(data["readings"]).filter_map { reading(_1) } }
    end

    def two_hour
      data = get("two-hr-forecast")
      item = hash(Array(data["items"]).first)
      from, to = time(hash(item["valid_period"])["start"]), time(hash(item["valid_period"])["end"])
      raise Unavailable, "NEA's 2-hour forecast had no forecast in it" unless from && to

      words = Array(item["forecasts"]).to_h { [ hash(_1)["area"], hash(_1)["forecast"] ] }
      areas = Array(data["area_metadata"]).filter_map do |area|
        area = hash(area)
        latitude, longitude = hash(area["label_location"]).values_at("latitude", "longitude")
        next unless words[area["name"]].is_a?(String) && latitude.is_a?(Numeric) && longitude.is_a?(Numeric)

        { "name" => area["name"], "latitude" => latitude, "longitude" => longitude, "words" => words[area["name"]] }
      end
      raise Unavailable, "NEA's 2-hour forecast had no areas in it" if areas.empty?

      { "from" => from.iso8601, "to" => to.iso8601, "areas" => areas }
    end

    def twenty_four_hour
      record = hash(Array(get("twenty-four-hr-forecast")["records"]).first)
      periods = Array(record["periods"]).filter_map do |period|
        period = hash(period)
        from, to = time(hash(period["timePeriod"])["start"]), time(hash(period["timePeriod"])["end"])
        regions = hash(period["regions"]).transform_values { hash(_1)["text"] }.select { _2.is_a?(String) }
        { "from" => from.iso8601, "to" => to.iso8601, "regions" => regions } if from && to && regions.any?
      end
      raise Unavailable, "NEA's 24-hour forecast had no forecast in it" if periods.empty?

      { "periods" => periods }
    end

    private

    def reading(reading)
      reading = hash(reading)
      at = time(reading["timestamp"])
      return nil unless at

      mm = Array(reading["data"]).each_with_object({}) do |station, out|
        station = hash(station)
        out[station["stationId"]] = station["value"] if station["value"].is_a?(Numeric)
      end
      { "at" => at.iso8601, "mm" => mm }
    end

    # What NEA sent where an object should be, or an empty one when it sent something else.
    def hash(value) = value.is_a?(Hash) ? value : {}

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
