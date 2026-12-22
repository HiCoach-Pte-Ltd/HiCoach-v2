require "jwt"
require "net/http"

module Identity
  module AppleToken
    ISSUER = "https://appleid.apple.com".freeze
    KEYS_URL = "https://appleid.apple.com/auth/keys".freeze
    KEYS_CACHE_KEY = "identity/apple_jwks".freeze
    REFRESH_THROTTLE_KEY = "identity/apple_jwks_refresh".freeze

    # Returns {uid:, email:, client_id:}. client_id is the one of APPLE_CLIENT_IDS the token was made for. email can be nil on later sign-ins (Apple only sends it the first time).
    # Raises InvalidToken unless the token is RS256-signed by Apple, unexpired, issued by Apple
    # and for one of APPLE_CLIENT_IDS.
    def self.verify(identity_token)
      audiences = Identity::ClientIds.for("APPLE_CLIENT_IDS")
      raise InvalidToken, "APPLE_CLIENT_IDS is not set" if audiences.empty?

      claims = decode(identity_token.to_s, audiences)
      raise InvalidToken, "email not verified" if claims["email"].present? && claims["email_verified"].to_s != "true"

      { uid: claims.fetch("sub"), email: claims["email"].presence, client_id: Array(claims["aud"]).first }
    rescue JWT::DecodeError, KeyError => e
      raise InvalidToken, e.message
    end

    # Apple's key set, cached for 24 hours. Tests stub this; nothing in tests touches the network.
    def self.jwks(force: false)
      Rails.cache.delete(KEYS_CACHE_KEY) if force
      Rails.cache.fetch(KEYS_CACHE_KEY, expires_in: 24.hours) { fetch_jwks }
    end

    def self.fetch_jwks
      response = Net::HTTP.get_response(URI(KEYS_URL))
      raise ProviderUnavailable, "Apple keys returned #{response.code}" unless response.is_a?(Net::HTTPSuccess)

      JSON.parse(response.body)
    rescue SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, JSON::ParserError => e
      raise ProviderUnavailable, e.message
    end
    private_class_method :fetch_jwks

    def self.decode(token, audiences)
      options = { algorithms: [ "RS256" ], iss: ISSUER, verify_iss: true, aud: audiences, verify_aud: true }
      JWT.decode(token, nil, true, options.merge(jwks: jwks_for(token))).first
    end
    private_class_method :decode

    # The cached key set, unless the token names a key id we have not seen: then Apple has probably
    # rotated its keys, so fetch fresh ones. At most once a minute, so forged tokens with random key
    # ids cannot make us hammer Apple.
    def self.jwks_for(token)
      keys = jwks
      kid = JWT.decode(token, nil, false).last["kid"]
      return keys if Array(keys["keys"]).any? { |k| k["kid"] == kid }
      return keys unless Rails.cache.write(REFRESH_THROTTLE_KEY, true, expires_in: 1.minute, unless_exist: true)

      jwks(force: true)
    end
    private_class_method :jwks_for
  end
end
