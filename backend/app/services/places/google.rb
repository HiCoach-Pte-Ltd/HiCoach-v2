require "net/http"

module Places
  # Google's Places API (New): https://developers.google.com/maps/documentation/places/web-service.
  # Two requests only: suggestions as a person types (Autocomplete), and one place's address and
  # position (Place Details, with only the fields of its cheapest price band, "Essentials").
  # The key travels in a header, never in the address, so it can't end up in a log.
  class Google
    BASE = "https://places.googleapis.com".freeze
    # Suggestions are for Singapore only for now.
    REGION = "sg".freeze
    DETAIL_FIELDS = "id,location,formattedAddress".freeze

    # http: what sends a request and returns the response (tests pass their own).
    def initialize(api_key:, http: nil)
      @api_key = api_key
      @http = http || method(:send_request)
    end

    def suggest(text, session: nil)
      body = { input: text, includedRegionCodes: [ REGION ], languageCode: "en" }
      body[:sessionToken] = session if session
      request = Net::HTTP::Post.new(URI("#{BASE}/v1/places:autocomplete"))
      request["Content-Type"] = "application/json"
      request.body = body.to_json
      Array(call(request)["suggestions"]).filter_map { suggestion(_1["placePrediction"]) }
    end

    def details(google_place_id, session: nil)
      raise NotFound, "not a Google place id" unless google_place_id.to_s.match?(GOOGLE_PLACE_ID)

      query = session ? "?#{{ sessionToken: session }.to_query}" : ""
      request = Net::HTTP::Get.new(URI("#{BASE}/v1/places/#{google_place_id}#{query}"))
      request["X-Goog-FieldMask"] = DETAIL_FIELDS
      answer = call(request)
      latitude, longitude = answer.dig("location", "latitude"), answer.dig("location", "longitude")
      raise Unavailable, "Google gave no position for the place" unless latitude.is_a?(Numeric) && longitude.is_a?(Numeric)

      Details.new(google_place_id: answer["id"].presence || google_place_id, address: answer["formattedAddress"].presence,
                  latitude: latitude, longitude: longitude)
    end

    private

    # "Kallang Tennis Centre" and "52 Stadium Rd, Singapore"; a suggestion without an id or a name is left out.
    def suggestion(prediction)
      return nil unless prediction.is_a?(Hash)

      id = prediction["placeId"].presence
      name = prediction.dig("structuredFormat", "mainText", "text").presence || prediction.dig("text", "text").presence
      return nil unless id && name

      Suggestion.new(google_place_id: id, name: name,
                     address: prediction.dig("structuredFormat", "secondaryText", "text").presence)
    end

    def call(request)
      request["X-Goog-Api-Key"] = @api_key
      parse(@http.call(request))
    end

    # Only Google's status word goes into the message (and so the logs), never the body.
    def parse(response)
      body = JSON.parse(response.body.presence || "{}")
      return body if response.is_a?(Net::HTTPSuccess)

      status = body.is_a?(Hash) ? body.dig("error", "status") : nil
      raise NotFound, "Google knows no such place" if response.is_a?(Net::HTTPNotFound)

      raise Unavailable, "Google answered #{response.code} #{status}".strip
    rescue JSON::ParserError
      raise Unavailable, "Google answered #{response.code} with something unreadable"
    end

    def send_request(request)
      uri = request.uri
      Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 3, read_timeout: 6) { _1.request(request) }
    rescue Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError, EOFError => e
      raise Unavailable, "Google couldn't be reached (#{e.class})"
    end
  end
end
