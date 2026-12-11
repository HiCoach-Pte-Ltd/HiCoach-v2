require "net/http"

module Trips
  # Google's Routes API, Compute Routes:
  # https://developers.google.com/maps/documentation/routes/compute_route_directions.
  # One request: the driving route between two places given by their Google ids, asking only for
  # its distance and time, with no live traffic, which keeps it in the cheapest price band
  # ("Essentials").
  # The key travels in a header, never in the address, so it can't end up in a log.
  class Google
    URL = "https://routes.googleapis.com/directions/v2:computeRoutes".freeze
    FIELDS = "routes.distanceMeters,routes.duration".freeze

    # http: what sends a request and returns the response (tests pass their own).
    def initialize(api_key:, http: nil)
      @api_key = api_key
      @http = http || method(:send_request)
    end

    def route(from_id, to_id)
      request = Net::HTTP::Post.new(URI(URL))
      request["Content-Type"] = "application/json"
      request["X-Goog-Api-Key"] = @api_key
      request["X-Goog-FieldMask"] = FIELDS
      request.body = { origin: { placeId: from_id }, destination: { placeId: to_id }, travelMode: "DRIVE",
                       routingPreference: "TRAFFIC_UNAWARE" }.to_json
      read(parse(@http.call(request)))
    end

    private

    # No route: Google answers with no routes. A route with no distance is one of 0 metres (Google
    # leaves out a number that is 0).
    def read(answer)
      route = Array(answer["routes"]).first
      return nil unless route.is_a?(Hash)

      metres = route["distanceMeters"] || 0
      raise Unavailable, "Google gave a distance that isn't a number" unless metres.is_a?(Integer) && metres >= 0

      Route.new(metres: metres, seconds: route["duration"].to_s.to_f.round) # "1234s"
    end

    # Only Google's status word goes into the message (and so the logs), never the body.
    def parse(response)
      body = JSON.parse(response.body.presence || "{}")
      body = {} unless body.is_a?(Hash)
      return body if response.is_a?(Net::HTTPSuccess)

      raise Unavailable, "Google answered #{response.code} #{body.dig('error', 'status')}".strip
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
