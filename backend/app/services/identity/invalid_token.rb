module Identity
  # The token failed a check: bad signature, wrong audience or issuer, expired, or unusable claims.
  class InvalidToken < StandardError; end
end
