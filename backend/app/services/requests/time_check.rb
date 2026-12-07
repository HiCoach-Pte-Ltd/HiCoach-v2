module Requests
  # Whether the coach can take a time when answering a request (plan, "Calls made"): only a
  # confirmed lesson or a group class with a student in it (time_taken; a class nobody has joined
  # holds nothing), an active series' hold (held_by_series) or a coach holiday (on_holiday) refuses it. Waiting requests, lesson links waiting for the student (they close
  # instead: DeclineCompeting) and Google Calendar busy time do not: the coach is choosing. Call it
  # inside CoachLock.with.
  module TimeCheck
    # Raises Requests::Refused when the time can't be taken. except_lesson: the lesson being moved,
    # which does not take its own time. except_series: a series being changed, whose hold moves too.
    # except_class: the group class being joined.
    def self.refuse_unless_free!(coach_profile, starts_at, ends_at, except_lesson: nil, except_series: nil, except_class: nil)
      refuse("time_taken") if lesson_at?(coach_profile, starts_at, ends_at, except_lesson)
      refuse("time_taken") if class_at?(coach_profile, starts_at, ends_at, except_class)

      holder = Series::Holds.holder(coach_profile, starts_at, ends_at, except: except_series)
      raise Refused.new("held_by_series", Copy.held_by_series(holder)) if holder

      refuse("on_holiday") if holiday_at?(coach_profile, starts_at, ends_at)
    end

    def self.lesson_at?(coach_profile, starts_at, ends_at, except_lesson)
      lessons = Lesson.where(coach_profile: coach_profile, status: "confirmed")
                      .where("starts_at < ? AND ends_at > ?", ends_at, starts_at)
      lessons = lessons.where.not(id: except_lesson.id) if except_lesson
      lessons.any? { Overlap.overlaps?(_1.starts_at, _1.ends_at, starts_at, ends_at) }
    end

    # Whether a group class with a student in it takes the time (also asked by Series::Extend).
    def self.class_at?(coach_profile, starts_at, ends_at, except_class = nil)
      classes = GroupClass.holding_time.where(coach_profile: coach_profile).where("starts_at < ? AND ends_at > ?", ends_at, starts_at)
      classes = classes.where.not(id: except_class.id) if except_class
      classes.any? { Overlap.overlaps?(_1.starts_at, _1.ends_at, starts_at, ends_at) }
    end

    # A holiday covers whole Singapore days, from 00:00 on starts_on to 00:00 after ends_on.
    def self.holiday_at?(coach_profile, starts_at, ends_at)
      CoachHoliday.overlapping(coach_profile.id, starts_at, ends_at).present?
    end

    def self.refuse(code)
      raise Refused.new(code, Copy.refusal(code))
    end

    private_class_method :lesson_at?, :holiday_at?, :refuse
  end
end
