# Lets the coach app in the browser call the API from its own address (decided 7 Dec 2026: the coach app
# ships in the browser first). A browser only lets a page read another address's answers when that address
# names the page's origin in Access-Control-Allow-Origin (CORS). Origins come from CORS_ORIGINS, a
# comma-separated list such as "https://coach.hicoach.app"; with none set, no origin is allowed. Only paths
# under /api/ are covered. Sign-in uses a bearer token, never cookies, so credentials are not allowed.
class ApiCors
  METHODS = "GET, POST, PATCH, PUT, DELETE, OPTIONS".freeze
  HEADERS = "Authorization, Content-Type, Accept".freeze
  MAX_AGE = "7200".freeze

  def initialize(app)
    @app = app
  end

  def call(env)
    return @app.call(env) unless env["PATH_INFO"].to_s.start_with?("/api/")

    origin = env["HTTP_ORIGIN"]
    allowed = origin.present? && self.class.origins.include?(origin)
    return preflight(allowed ? origin : nil) if env["REQUEST_METHOD"] == "OPTIONS" && env["HTTP_ACCESS_CONTROL_REQUEST_METHOD"]

    status, headers, body = @app.call(env)
    vary(headers)
    headers["access-control-allow-origin"] = origin if allowed
    [ status, headers, body ]
  end

  def self.origins
    ENV["CORS_ORIGINS"].to_s.split(",").map { _1.strip.chomp("/") }.reject(&:empty?)
  end

  private

  # The browser asks first whether it may send the call; an origin not on the list gets no permission.
  def preflight(origin)
    headers = { "vary" => "Origin" }
    if origin
      headers.merge!("access-control-allow-origin" => origin, "access-control-allow-methods" => METHODS,
                     "access-control-allow-headers" => HEADERS, "access-control-max-age" => MAX_AGE)
    end
    [ 204, headers, [] ]
  end

  def vary(headers)
    existing = headers["vary"].to_s.split(",").map(&:strip)
    headers["vary"] = (existing | [ "Origin" ]).join(", ")
  end
end
