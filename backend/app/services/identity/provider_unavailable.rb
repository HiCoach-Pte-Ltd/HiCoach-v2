module Identity
  # Google's or Apple's public keys could not be fetched. Not the user's fault.
  class ProviderUnavailable < StandardError; end
end
