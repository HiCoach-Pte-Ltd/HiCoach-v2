module Chat
  # How fast a coach usually replies (spec, "Chat, 8 Dec 2026"): the middle one of their reply times
  # over the last 30 days (the median, so one slow weekend doesn't spoil it), shown once they have 5.
  # A reply time runs from a student's first unanswered message to the coach's next message, with the
  # hours from 10 pm to 10 am left out (Message#reply_seconds).
  class ResponseTime
    WINDOW = 30.days
    MINIMUM_REPLIES = 5
    # The typical time is rounded up to one of these. A day is the 12 counted hours of one day.
    STEPS = [
      [ 15.minutes, "15 minutes" ], [ 30.minutes, "30 minutes" ], [ 1.hour, "1 hour" ], [ 2.hours, "2 hours" ],
      [ 4.hours, "4 hours" ], [ 8.hours, "8 hours" ], [ 12.hours, "1 day" ]
    ].freeze

    def initialize(coach_profile, now: Time.current)
      @coach = coach_profile
      @now = now
    end

    # "Usually replies within 1 hour", or nil until there are enough replies, and for a coach who
    # can no longer reply: one who closed their own account, whose chats stay to be read.
    def line
      return nil if Identity::Access.closed?(@coach.user)

      typical = seconds
      return nil unless typical

      step = STEPS.find { |limit, _| typical <= limit.to_i }
      step ? "Usually replies within #{step.last}" : "Usually replies in more than a day"
    end

    # The typical reply time in counted seconds, or nil.
    def seconds
      times = Message.joins(:conversation).where(conversations: { coach_profile_id: @coach.id }, sent_by: "coach")
                     .where.not(reply_seconds: nil).where(created_at: (@now - WINDOW)..@now)
                     .order(:reply_seconds).pluck(:reply_seconds)
      return nil if times.size < MINIMUM_REPLIES

      middle = times.size / 2
      times.size.odd? ? times[middle] : (times[middle - 1] + times[middle]) / 2.0
    end
  end
end
