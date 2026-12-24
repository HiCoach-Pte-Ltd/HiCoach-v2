# Reading a holiday's first and last day, "YYYY-MM-DD", from the request. Anything else is refused
# as invalid_date.
module HolidayDates
  DATE_FORMAT = /\A\d{4}-\d{2}-\d{2}\z/

  private

  def dates
    { starts_on: parse_date(params.require(:starts_on)), ends_on: parse_date(params.require(:ends_on)) }
  end

  # Only when both are sent: a change of dates; without them, removing.
  def dates_if_sent = params.key?(:starts_on) || params.key?(:ends_on) ? dates : {}

  # The holiday's dates as the question showed them, sent back with the press.
  def seen_dates = params.values_at(:seen_starts_on, :seen_ends_on)

  def parse_date(text)
    raise ArgumentError unless text.is_a?(String) && text.match?(DATE_FORMAT)

    Date.iso8601(text)
  rescue ArgumentError
    raise ::Requests::Refused.new("invalid_date", Copy.refusal("holiday_date"))
  end
end
