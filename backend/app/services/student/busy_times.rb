module Student
  # When the student's own calendar has something (Google Calendar, or Apple Calendar on their iPhone), for every
  # page where they pick a lesson's time: the booking page, moving a lesson and another time for a skipped week
  # (spec, "Google Calendar sync"). A clashing time is marked "Busy for you" and can still be picked. With no
  # calendar, or one HiCoach can't read, nothing is marked.
  class BusyTimes
    WORDS = "Busy for you".freeze

    # user: whoever is signed in; nil when nobody is.
    def initialize(user, now:)
      @user = user
      @now = now
    end

    # Whether the student has a calendar whose busy times are kept: the page then says what "Busy for you" means.
    def calendar?
      return @calendar if defined?(@calendar)

      @calendar = @user.present? && @user.calendar_connections.with_busy_times.exists?
    end

    def at?(starts_at, ends_at)
      @blocks ||= calendar? ? @user.calendar_busy_blocks.where("ends_at > ?", @now).to_a : []
      @blocks.any? { _1.starts_at < ends_at && _1.ends_at > starts_at }
    end

    # "your calendar" for an iPhone's (spec, slice 9's choice 12).
    def line
      "#{WORDS}: your #{Copy.calendar_name(CalendarConnection.all_google?([ @user ]))} has something then. You can still book it."
    end
  end
end
