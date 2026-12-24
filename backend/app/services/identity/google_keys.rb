require "googleauth/id_tokens"

module Identity
  # Google's public keys, kept while the server runs. Google's own library notes that it asked before it asks, so after one
  # fault it refuses every sign-in for an hour. This one asks again within seconds.
  class GoogleKeys < Google::Auth::IDTokens::JwkHttpKeySource
    # A token that fits none of the keys: Google may have new ones. At most once a minute, whatever people send.
    ASK_AGAIN_AFTER = 1.minute

    def self.current = @current ||= new(Google::Auth::IDTokens::OAUTH2_V3_CERTS_URL)

    def refresh_keys
      @monitor.synchronize do
        next current_keys if @read_at&.after?(ASK_AGAIN_AFTER.ago)

        @current_keys = Array(interpret_json(ProviderKeys.fetch("Google", uri)))
        @read_at = Time.current
        @current_keys
      end
    end
  end
end
