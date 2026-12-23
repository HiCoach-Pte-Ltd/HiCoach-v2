# What a request's JSON may be. Every request is read before anyone knows who sent it.
module JsonRequests
  # "[]" is sent as 2 letters and takes several hundred times that to hold: 256 KB of them, from a few people at once,
  # stopped the server for everybody (tried 24 Dec 2026). Forms have such a limit already (Rack's, 4,096 values). The
  # largest honest request is an iPhone's calendar: 2,000 lessons of 6 values each (PhoneCalendars::MOST_EVENTS). Commas
  # and brackets inside words count too, which these leave room for.
  MOST_LISTS = 10_000
  MOST_VALUES = 50_000

  def self.too_many?(body) = body.count("[{") > MOST_LISTS || body.count(",") > MOST_VALUES
end

json = ActionDispatch::Request.parameter_parsers.fetch(:json)
ActionDispatch::Request.parameter_parsers = ActionDispatch::Request.parameter_parsers.merge(
  json: lambda do |body|
    raise JSON::ParserError, "the request holds too many values" if JsonRequests.too_many?(body)

    json.call(body)
  rescue JSON::ParserError => e
    # The parser's own error quotes the request from where it goes wrong, which can be a password.
    raise JSON::ParserError, (JsonRequests.too_many?(body) ? e.message : "the request isn't JSON"), cause: nil
  end
)
