# Stands in for Apple (Identity::AppleClient) in tests of ending a Sign in with Apple. traded: the codes it was given,
# answered with "token-for-<code>"; ended: the tokens it was told to end, with their client. Set down, it answers neither.
class AppleStandIn
  attr_reader :traded, :ended
  attr_accessor :down

  # Puts one in Apple's place for the block and gives it to it.
  def self.with
    before = Identity::AppleLinks.client
    Identity::AppleLinks.client = apple = new
    yield apple
  ensure
    Identity::AppleLinks.client = before
  end

  def initialize
    @traded = []
    @ended = []
  end

  def refresh_token(client_id:, code:, redirect_uri:)
    answer
    @traded << [ client_id, code, redirect_uri ]
    "token-for-#{code}"
  end

  def revoke(client_id:, refresh_token:)
    answer
    @ended << [ client_id, refresh_token ]
  end

  private

  def answer = down && raise(Identity::AppleLinks::Unavailable, "Apple answered 503")
end
