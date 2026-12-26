module StudentHolidays
  # What setting a holiday for whole Singapore days would do, before it is set (spec, "Holiday
  # periods", "Series cancellations and holidays" and "Student holidays", 9 Dec 2026). Changes
  # nothing; Set applies what it plans. For the learners who are away, with every coach:
  #   items     every booked lesson in the dates that hasn't started, which is cancelled as the
  #             student's own cancellation (free before the coach's window closes, charged inside
  #             it), and every week of an active weekly lesson with no lesson made yet, which is
  #             skipped (lesson nil), earliest first. A lesson or week that overlaps the dates at all
  #             is in them
  #   bookings  the bookings in the dates that still wait for the coach, which are taken back
  #   places    the places in group classes in the dates that haven't started, which are given up
  #             (Joshua, 9 Dec 2026); a member of a weekly class keeps the later weeks
  # A lesson link the coach sent and nobody confirmed is left alone, and so is a weekly request
  # that waits for the coach: its weeks in the holiday are skipped when it is accepted (Series::Extend).
  # A holiday a coach sets for one student (coach:) plans only what is with that coach, and leaves
  # the bookings that wait for the coach to the coach to answer.
  # Refuses (Requests::Refused): invalid_date (not dates, the end before the start, the start before
  # today), holiday_nobody (no one ticked), holiday_overlaps (one of them already has a holiday of
  # their own sharing a day; for a coach's holiday, also one that coach set).
  class Plan
    # lesson: the Lesson, or nil for a week not made yet. series: the active series it is a week
    # of, or nil. decision: Cancellations::Rules' for the lesson, or nil.
    Item = Struct.new(:lesson, :series, :learner, :payer, :coach, :starts_at, :ends_at, :usual_starts_at, :decision, keyword_init: true)
    # A weekly lesson or class that loses a week, and the day it starts again.
    Resume = Data.define(:learner, :coach, :date)

    LOOKAHEAD = 1.year

    attr_reader :user, :learners, :starts_on, :ends_on, :coach

    # learners: who is away, each one of StudentHolidays.people(user), or, for a coach's holiday,
    # the one student. coach: the CoachProfile a coach's holiday is for, or nil for the student's
    # own. except: a holiday that may share these days (Change plans the days a change of dates
    # adds to that holiday).
    def initialize(user, learners:, starts_on:, ends_on:, now:, except: nil, coach: nil)
      @user = user
      @learners = learners
      @starts_on = starts_on
      @ends_on = ends_on
      @now = now
      @except = except
      @coach = coach
    end

    def validate!
      unless [ @starts_on, @ends_on ].all?(Date) && @ends_on >= @starts_on && @starts_on >= @now.in_time_zone.to_date
        refuse("invalid_date", Copy.refusal("holiday_date"))
      end
      refuse("invalid_date", Copy.refusal("holiday_too_long")) if Holidays.too_long?(@starts_on, @ends_on)
      refuse("holiday_nobody", Copy.refusal("holiday_nobody")) if @learners.empty?

      taken = StudentHolidays::Plan.covering(StudentHoliday.where(learner_id: learner_ids), @coach).where.not(id: @except&.id)
                                   .where("starts_on <= ? AND ends_on >= ?", @ends_on, @starts_on).includes(:learner).order(:starts_on).first
      return unless taken

      own = taken.learner.user_id == @user.id
      refuse("holiday_overlaps", own ? Copy.refusal("holiday_overlaps") : Copy.child_holiday_overlaps(taken.learner.name))
    end

    def items
      @items ||= (lesson_items + week_items).sort_by { [ _1.starts_at, _1.learner.name ] }
    end

    # The holidays that already cover a coach's lessons with a learner: the learner's own, and one
    # that coach set. With no coach, the learner's own.
    def self.covering(holidays, coach)
      coach ? holidays.where("coach_profile_id IS NULL OR coach_profile_id = ?", coach.id) : holidays.where(coach_profile_id: nil)
    end

    def bookings
      return @bookings = [] if @coach

      @bookings ||= in_dates(Lesson.where(learner_id: learner_ids).waiting_for_coach)
                    .where("recurring_series_id IS NULL OR recurring_series_id NOT IN " \
                           "(SELECT id FROM recurring_series WHERE status = 'waiting_for_coach')")
                    .includes(:learner, :payer, coach_profile: :user).order(:starts_at, :id)
                    .select { Family.member?(@user, _1) }
    end

    def places
      @places ||= GroupClassPlace.confirmed.where(learner_id: learner_ids).joins(:group_class)
                                 .where(group_classes: { status: "open", **with_coach })
                                 .where("group_classes.starts_at < ? AND group_classes.ends_at > ? AND group_classes.starts_at > ?",
                                        day_end, day_start, @now)
                                 .includes(:learner, :payer, group_class: [ :group_class_series, { coach_profile: :user } ])
                                 .sort_by { [ _1.group_class.starts_at, _1.learner.name ] }
    end

    # Every coach the holiday changes something with, in one fixed order (Set locks them in it).
    def coaches
      @coaches ||= (items.map(&:coach) + bookings.map(&:coach_profile) + places.map { _1.group_class.coach_profile }).uniq.sort_by(&:id)
    end

    # Nothing booked in the dates: the holiday only keeps new weekly lessons from being made.
    def empty? = items.empty? && bookings.empty? && places.empty?

    # What setting it does, to compare and never to show (Shown): each lesson, week, booking and place in the dates,
    # when it is, and what it costs or gives back.
    def shown = Digest::SHA256.hexdigest(facts.to_json)

    def facts
      [ items.map { [ _1.lesson&.id || _1.series.id, _1.starts_at.to_i, *(::Lessons::CancelByStudent.cost([ _1.lesson ], now: @now) if _1.lesson) ] },
        bookings.map { [ _1.id, _1.starts_at.to_i, Requests::TakeBack.shown(_1) ] },
        places.map { [ _1.id, _1.group_class.starts_at.to_i, GroupClasses::LateCancel.cost_cents(_1, now: @now) ] } ]
    end

    # Each weekly lesson that loses a week, with the first day it happens again after the holiday.
    def resumes
      @resumes ||= items.filter_map(&:series).uniq.filter_map do |series|
        week = Series::Occurrences.new(series).between(day_end, day_end + LOOKAHEAD).find { _1.status != "skipped" }
        Resume.new(learner: series.learner, coach: series.coach_profile, date: week.starts_at.in_time_zone.to_date) if week
      end
    end

    # The same for each weekly class, from the places they have after the holiday.
    def class_resumes
      @class_resumes ||= places.select { _1.group_class.weekly? }.uniq { [ _1.learner_id, _1.group_class.group_class_series_id ] }.filter_map do |place|
        series_id = place.group_class.group_class_series_id
        back = GroupClassPlace.confirmed.where(learner_id: place.learner_id).joins(:group_class)
                              .where(group_classes: { status: "open", group_class_series_id: series_id, starts_at: day_end.. }).minimum("group_classes.starts_at")
        Resume.new(learner: place.learner, coach: place.group_class.coach_profile, date: back.in_time_zone.to_date) if back
      end
    end

    private

    def learner_ids = @learners.map(&:id)

    # Only what is with the coach a coach's holiday is for.
    def with_coach = @coach ? { coach_profile_id: @coach.id } : {}

    def day_start = @starts_on.in_time_zone

    # The start of the day after the last, so the whole of the last day is in.
    def day_end = (@ends_on + 1).in_time_zone

    # Nothing that has started is touched, even on the first day. A week that starts the evening
    # before and runs past midnight overlaps the first day, so the search starts a day early.
    def from = [ day_start - 1.day, @now ].max

    def in_dates(lessons)
      lessons.where("starts_at < ? AND ends_at > ?", day_end, day_start).where("starts_at > ?", @now)
    end

    def lesson_items
      lessons = in_dates(Lesson.where(learner_id: learner_ids, status: "confirmed", **with_coach))
                .includes(:learner, :payer, :recurring_series, coach_profile: :user)
      lessons.map do |lesson|
        series = lesson.recurring_series if lesson.recurring_series&.status == "active" && lesson.series_usual_starts_at
        Item.new(lesson: lesson, series: series, learner: lesson.learner, payer: lesson.payer, coach: lesson.coach_profile,
                 starts_at: lesson.starts_at, ends_at: lesson.ends_at, usual_starts_at: lesson.series_usual_starts_at,
                 decision: Cancellations::Rules.decide(lesson: lesson, kind: "student_holiday", now: @now))
      end
    end

    # The weeks of every active weekly lesson that fall in the dates and have no lesson (made, moved
    # away or cancelled); a week already skipped is not one.
    def week_items
      series = RecurringSeries.where(learner_id: learner_ids, status: "active", **with_coach)
                              .includes(:learner, :payer, :series_periods, :series_weeks, coach_profile: :user)
      series.flat_map do |one|
        occurrences = Series::Occurrences.new(one)
        weeks = occurrences.between(from, day_end).select { _1.ends_at > day_start }
                           .reject { _1.status == "skipped" || _1.starts_at <= @now }
        made = occurrences.lessons_for(weeks)
        weeks.reject { made.key?(_1.usual_starts_at) }.map do |week|
          Item.new(series: one, learner: one.learner, payer: one.payer, coach: one.coach_profile, starts_at: week.starts_at,
                   ends_at: week.ends_at, usual_starts_at: week.usual_starts_at)
        end
      end
    end

    def refuse(code, message)
      raise ::Requests::Refused.new(code, message)
    end
  end
end
