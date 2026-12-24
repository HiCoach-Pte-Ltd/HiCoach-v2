# A change that may be sent again because its answer was lost.
module SentAgainOnce
  private

  # Makes the change (the block). Refused although this login has done just that already (done, asked of SentAgain), it
  # goes on, returning nil, and the action answers as it did the first time.
  def once(done:)
    yield
  rescue ::Requests::Refused
    raise unless done.call
  end
end
