module Student
  # What is said about cancelling before a lesson is booked, by the booking page and by a lesson link, so the two always
  # agree. window: whoever has the cancellation window, the coach or the lesson.
  module CancelLine
    # How many of these lessons are already past their free cancelling, so booking them is paying for them. 0 when none
    # of those would cost anything. confirming: the login about to accept a lesson link (Lessons::Payment).
    def self.late(lessons, now:, confirming: nil)
      late = lessons.select { _1.cancellation_window_closes_at < now }
      costs = late.any? do |lesson|
        payment = Lessons::Payment.new(lesson, now: now, confirming: confirming)
        payment.credit_minutes.positive? || payment.no_trip_card_cents.positive?
      end
      costs ? late.size : 0
    end

    # late: how many of the lessons asked for, the earliest ones, are past it; all: whether that is every one of them.
    # booked: what books them, "once Daniel accepts". noun: "class" for a group class.
    def self.words(window, late, booked:, all: false, noun: "lesson")
      free = "ree to cancel until #{before(window)}."
      return "F#{free}" if late.zero?

      one = late == 1
      which = if all then one ? "This #{noun} is" : "These #{noun.pluralize} are"
      else one ? "The first #{noun} is" : "The first #{late} #{noun.pluralize} are"
      end
      "#{which} #{late_words(window)}: #{booked}, you pay for #{one ? 'it' : 'them'} even if you cancel." \
        "#{" Later ones are f#{free}" unless all}"
    end

    # One lesson asked for at a time already past it. several: more than one time can be picked for it, and only the one
    # the coach accepts counts. pays: "you pay", or "Lisa pays" to the parent who doesn't.
    def self.late_time(window, several:, booked:, pays:)
      which, what = several ? [ "For a time", "the lesson" ] : [ "This lesson is", "it" ]
      "#{which} #{late_words(window)}: #{booked}, #{pays} for #{what} even if you cancel."
    end

    # "24 hours before" or "8 pm the night before".
    def self.before(window)
      return "#{CancellationWindow.clock(window.cancellation_night_before_minute)} the night before" if window.cancellation_night_before_minute

      "#{hours(window)} before"
    end

    # Also said of a new time for a booked lesson (LateNewTime).
    def self.late_words(window)
      return "past free cancelling, #{before(window)}" if window.cancellation_night_before_minute

      "less than #{hours(window)} away"
    end

    def self.hours(window) = "#{window.cancellation_window_hours} #{'hour'.pluralize(window.cancellation_window_hours)}"
    private_class_method :hours
  end
end
