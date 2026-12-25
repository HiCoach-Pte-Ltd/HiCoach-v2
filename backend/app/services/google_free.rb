# Google Maps gives a number of requests of each kind free in its month, and bills those after it (spec, "Lesson places
# from Google Maps", what it costs). Nothing stops there: staff are told in one "Error report:" line, which emails them
# (docs/deploy/live.md, "Watching it"), as a month passes it.
module GoogleFree
  A_MONTH = 10_000
  WHAT = {
    "distances" => "distances, at about US$5 for each 1,000",
    "suggestions" => "place suggestions, at about US$2.83 for each 1,000",
    "look_ups" => "place look-ups, at about US$5 for each 1,000"
  }.freeze

  class Used < StandardError; end

  def self.tell(kind, was:, now:)
    return unless was <= A_MONTH && now > A_MONTH

    Rails.error.report(Used.new("Google Maps bills the rest of this month's #{WHAT.fetch(kind)}"), handled: true,
                       context: { what_it_means: "The #{A_MONTH.to_fs(:delimited)} free ones of Google's month are used. Nothing stops, and prices and " \
                                                 "bookings stay as they are. You are told once a month for each kind" })
  end
end
