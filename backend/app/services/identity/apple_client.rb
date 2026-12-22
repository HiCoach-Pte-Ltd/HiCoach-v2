require "jwt"
require "net/http"

module Identity
  # The two calls AppleLinks makes to Apple's Sign in with Apple REST API, read on 23 Dec 2026:
  # developer.apple.com/documentation/signinwithapplerestapi, "Generate and validate tokens" and "Revoke tokens".
  # Each is signed with a client secret: a short-lived note signed with HiCoach's Sign in with Apple key.
  class AppleClient
    URL = "https://appleid.apple.com".freeze
    SECRET_LASTS = 5.minutes

    # nil, which is off, unless all three are set and the key can be read.
    def self.from_env
      team_id, key_id, key = ENV.values_at("APPLE_TEAM_ID", "APPLE_SIGN_IN_KEY_ID", "APPLE_SIGN_IN_KEY").map { _1.to_s.strip.presence }
      return unless team_id && key_id && key

      # Pasted on one line, the .p8 file's line breaks can arrive as \n in letters.
      new(team_id:, key_id:, key: OpenSSL::PKey::EC.new(key.gsub("\\n", "\n")))
    rescue OpenSSL::PKey::PKeyError
      Rails.logger.error("Ending Sign in with Apple is off: APPLE_SIGN_IN_KEY isn't the text of a .p8 key from Apple.")
      nil
    end

    # http: a request in, an answer out; tests give their own.
    def initialize(team_id:, key_id:, key:, http: nil)
      @team_id = team_id
      @key_id = key_id
      @key = key
      @http = http || method(:send_request)
    end

    # The token for the one-time code of a sign-in. The code works once, for 5 minutes.
    def refresh_token(client_id:, code:, redirect_uri:)
      fields = { code:, grant_type: "authorization_code", redirect_uri: }.compact
      JSON.parse(post("/auth/token", client_id, **fields).body).fetch("refresh_token")
    rescue JSON::ParserError, KeyError
      raise AppleLinks::Unavailable, "Apple's answer had no token"
    end

    # Ends the sign-in the token stands for. Apple answers the same for one that has already ended.
    def revoke(client_id:, refresh_token:)
      post("/auth/revoke", client_id, token: refresh_token, token_type_hint: "refresh_token")
    end

    private

    def post(path, client_id, **fields)
      request = Net::HTTP::Post.new(URI("#{URL}#{path}"))
      request.set_form_data(client_id:, client_secret: secret(client_id), **fields)
      response = @http.call(request)
      return response if response.is_a?(Net::HTTPSuccess)

      raise AppleLinks::Unavailable, "Apple answered #{response.code} #{error_code(response)}".strip
    end

    def secret(client_id)
      now = Time.current.to_i
      JWT.encode({ iss: @team_id, iat: now, exp: now + SECRET_LASTS.to_i, aud: URL, sub: client_id }, @key, "ES256", kid: @key_id)
    end

    # Apple's word for what was wrong ("invalid_client": the key, its id or the team's), never anything of the person's.
    def error_code(response)
      JSON.parse(response.body.to_s)["error"].to_s[/\A[a-z_]{1,40}\z/]
    rescue JSON::ParserError, TypeError
      nil
    end

    def send_request(request)
      uri = request.uri
      Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 20) { _1.request(request) }
    rescue Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError, EOFError => e
      raise AppleLinks::Unavailable, "Apple couldn't be reached (#{e.class})"
    end
  end
end
