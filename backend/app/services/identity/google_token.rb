require "googleauth/id_tokens"

module Identity
  module GoogleToken
    # Returns {uid:, email:, name:, hd:}; hd is the Google Workspace domain, or nil for a personal account. Raises InvalidToken unless the token is signed by Google,
    # unexpired, issued for one of GOOGLE_CLIENT_IDS, and carries a verified email, and ProviderUnavailable when its keys can't be read.
    def self.verify(id_token)
      audiences = Identity::ClientIds.for("GOOGLE_CLIENT_IDS")
      # An empty list would make googleauth skip the audience check, so refuse instead.
      raise InvalidToken, "GOOGLE_CLIENT_IDS is not set" if audiences.empty?

      claims = Google::Auth::IDTokens::Verifier.new(key_source: GoogleKeys.current, aud: audiences, iss: Google::Auth::IDTokens::OIDC_ISSUERS)
                                             .verify(id_token.to_s)
      raise InvalidToken, "email not verified" unless claims["email"].present? && claims["email_verified"].to_s == "true"

      { uid: claims.fetch("sub"), email: claims["email"], name: claims["name"], hd: claims["hd"].presence }
    rescue Google::Auth::IDTokens::VerificationError, JWT::DecodeError, KeyError => e
      raise InvalidToken, e.message
    rescue Google::Auth::IDTokens::KeySourceError => e
      raise ProviderUnavailable, e.message
    end
  end
end
