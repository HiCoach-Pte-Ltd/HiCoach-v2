module Student
  # Said before a lesson is moved to a time that is already past its free cancelling, as the booking page says it of
  # a lesson booked that late (BookingPage#cancel_line; spec, "Student side, 8 Dec 2026"): "The new time is less than
  # 24 hours away: once you accept, you pay for the lesson even if you cancel." Moving itself is free. It isn't said
  # of a lesson that costs nothing, or of one that can't be cancelled free where it is now either.
  module LateNewTime
    # starts: the new times that can be picked. accepts: "you accept" or "Daniel accepts". Nil when none is that late.
    def self.line(lesson, user, starts, accepts:, now:)
      late = starts.select { |at| late?(lesson, at, now: now) }
      return if late.empty?

      which = late.size == starts.size ? "The new time is" : "For a time"
      pays = user.id == lesson.payer_id ? "you pay" : "#{Copy.first_name(lesson.payer.name)} pays"
      "#{which} #{CancelLine.late_words(lesson)}: once #{accepts}, #{pays} for the lesson even if you cancel."
    end

    # Whether it is said of this start.
    def self.late?(lesson, start, now:)
      return false if Cancellations::Rules.free?(lesson) || now > lesson.cancellation_window_closes_at

      now > [ lesson.cancellation_window_closes_before(start), lesson.free_cancel_until ].compact.max
    end
  end
end
