module Coach
  # The Holiday-review screen: what setting a holiday for whole Singapore days would do, before the
  # coach sets it (spec, "Coach holidays", "Series cancellations and holidays" and "Coach journeys:
  # rules decided 6 Dec 2026"). Changes nothing; Holidays::Set applies what it plans.
  #   lessons   every lesson that would be cancelled (confirmed, or a lesson link waiting for the student,
  #             not started) and every week of an active series with no lesson yet, which would be
  #             skipped (a card with id null), earliest first. A lesson or week that overlaps the dates
  #             at all is in them: one that runs past midnight into the first day too (spec, 7 Dec 2026)
  #   warning   a sentence with the holiday's length when it is longer than one month, in case the
  #             dates were a slip; there is no maximum length
  #   classes   every group class in the dates that hasn't started (a one-off class, or a week of a
  #             weekly class that is made), which would be cancelled: the holiday comes first (spec,
  #             "Leaving and cancelling a class", 8 Dec 2026). A weekly class's later weeks in the
  #             dates have no class either, and what_happens says so (GroupClasses::ExtendWeekly). A class follows the lesson rules: one with a student in it
  #             that is less than 24 hours away gets the coach a point (within_24_hours)
  #   requests  the waiting bookings in the dates, which are declined (no point); a series request is
  #             not declined: only its weeks in the holiday are skipped, when it is accepted
  #   students  each payer's row (named for the learner when a parent pays) and when lessons resume
  # The 24-hour rule counts from the moment the holiday is set (now): a lesson less than 24 hours away
  # gets the coach a point, one exactly 24 hours away does not.
  # Refuses (Requests::Refused): invalid_date (not dates, the end before the start, the start before
  # today, longer than Holidays::LONGEST), holiday_overlaps (another holiday of the coach shares a day).
  class HolidayPreview
    # lesson: the Lesson, or nil for a series week not created yet. series: the active series it belongs
    # to, or nil. payment: Lessons::Payment, or nil.
    Item = Struct.new(:lesson, :series, :learner, :payer, :starts_at, :ends_at, :usual_starts_at, :payment, :decision, keyword_init: true)
    # kind: :resume (a series lost a week), :carry_on (only one-off lessons), or nil.
    StudentRow = Struct.new(:payer, :learner, :items, :kind, :date, keyword_init: true)

    LOOKAHEAD = 1.year

    # except: a holiday of the coach's that may share these days (Holidays::Change previews the days a
    # change of dates adds to that holiday).
    def initialize(coach_profile, starts_on:, ends_on:, now:, except: nil)
      @coach = coach_profile
      @starts_on = starts_on
      @ends_on = ends_on
      @now = now
      @except = except
    end

    def call
      validate!
      read_holds
      { starts_on: @starts_on.iso8601, ends_on: @ends_on.iso8601, days: (@ends_on - @starts_on).to_i + 1,
        set_at: @now.in_time_zone.iso8601,
        warning: HolidayLines.long_warning(@starts_on, @ends_on),
        lessons: items.map { lesson_entry(_1) },
        classes: class_entries,
        requests: { count: declined_requests.size, line: HolidayLines.requests(declined_requests.map { learner_of(_1).name }) },
        students: student_rows.map { { name: name(_1), line: line(_1) } },
        what_happens: what_happens,
        shown: shown,
        done: nil }
    end

    # What setting it does, to compare and never to show (Shown): each lesson, week and class cancelled, when it is,
    # whether it gives a penalty point and the credit that goes back, and each request declined.
    def shown = Digest::SHA256.hexdigest(facts.to_json)

    def facts
      [ items.map { [ _1.lesson&.id || _1.series.id, _1.starts_at.to_i, _1.decision&.penalty_reason, _1.payment&.freed&.back&.minutes,
                      *(Payments::TakenEarly.mark([ _1.lesson ]) if _1.lesson) ] },
        classes.map { [ _1.id, _1.starts_at.to_i, late_classes.include?(_1) ] }, declined_requests.map(&:id) ]
    end

    # What is planned, in order; each needs call (or validate!) to have run first.
    def items
      @items ||= (lesson_items + week_items).sort_by { [ _1.starts_at, _1.learner.name ] }
    end

    # The group classes in the dates that would be cancelled, earliest first.
    def classes
      @classes ||= in_dates(GroupClass.where(coach_profile: @coach, status: "open")).includes(:sport).order(:starts_at, :id).to_a
    end

    # How many students are in each of those classes, by class id.
    def class_joined
      @class_joined ||= GroupClasses::Card.joined_counts(classes)
    end

    # The classes that get the coach a penalty point: a student is in, and less than 24 hours away.
    def late_classes
      @late_classes ||= classes.select do
        Cancellations::Rules.class_penalty_reason(_1, kind: "coach_holiday", joined: class_joined[_1.id], set_at: @now)
      end
    end

    # Lesson links no one has claimed in the dates: withdrawn with the holiday, with no one to tell, so
    # they are not among the items (Holidays::Set).
    def unclaimed_links
      @unclaimed_links ||= in_dates(Lesson.where(coach_profile: @coach, status: "waiting_for_student", payer_id: nil)).to_a
    end

    # The requests in the dates that are declined (no point), oldest first: waiting bookings and a
    # student's waiting request to move one lesson into them (the lesson stays where it is), each when
    # its time overlaps the dates (as TimeCheck's on_holiday does). A series change is left: its weeks in
    # the holiday are skipped weeks when it is accepted. A request on a lesson the holiday cancels is
    # not here: the cancellation lapses it, and it is not named.
    def declined_requests
      @declined_requests ||= (Requests.waiting_bookings(@coach).includes(:learner, :payer)
                                      .where("starts_at < ? AND ends_at > ?", day_end, day_start).to_a + reschedules_into_dates(student: true))
                             .sort_by { [ _1.created_at, _1.id ] }
    end

    # The coach's own proposals to move one lesson into the dates, still waiting for the student: they
    # lapse, with no notification (nothing was asked of the coach, so nothing is counted).
    def lapsed_proposals
      @lapsed_proposals ||= reschedules_into_dates(student: false)
    end

    def student_rows
      @student_rows ||= items.group_by { [ _1.payer, _1.learner ] }.map do |(payer, learner), group|
        StudentRow.new(payer: payer, learner: learner, items: group, **resumes(learner, group))
      end
    end

    # The Holiday-done card for the lessons and the group classes cancelled.
    def done
      cancelled = items.select(&:lesson)
      payers = Copy.line_names(cancelled.map { _1.payer.name })
      joined = class_joined
      HolidayLines.done(
        lessons: cancelled.map { [ _1.learner.name, payers[_1.payer.name], _1.starts_at, _1.payment ] },
        told: student_rows.map { _1.payer.name }.uniq,
        resumes: student_rows.select(&:date).map { [ _1.learner.name, _1.date ] },
        classes: classes.map { [ _1.shown_title, _1.starts_at, joined[_1.id] ] }
      )
    end

    def validate!
      unless [ @starts_on, @ends_on ].all?(Date) && @ends_on >= @starts_on && @starts_on >= @now.in_time_zone.to_date
        raise ::Requests::Refused.new("invalid_date", Copy.refusal("holiday_date"))
      end
      raise ::Requests::Refused.new("invalid_date", Copy.refusal("holiday_too_long")) if Holidays.too_long?(@starts_on, @ends_on)

      others = CoachHoliday.where(coach_profile: @coach)
      others = others.where.not(id: @except.id) if @except
      return unless others.where("starts_on <= ? AND ends_on >= ?", @ends_on, @starts_on).exists?

      raise ::Requests::Refused.new("holiday_overlaps", Copy.refusal("holiday_overlaps"))
    end

    private

    def learner_of(request) = request.is_a?(RescheduleRequest) ? request.lesson.learner : request.learner

    # A request offering several times (decided 7 Dec 2026) goes only when none of its times is left
    # to pick: each is in the dates or no longer free. Otherwise it stays, and its times in the dates
    # show as "No longer free" once the holiday is set.
    def reschedules_into_dates(student:)
      scope = Requests.waiting_reschedules_all_sides(@coach).where(scope: "this_lesson").includes(:reschedule_request_times, lesson: :learner)
                      .where("new_starts_at < ? AND new_ends_at > ?", day_end, day_start)
      scope = student ? scope.where.not(requested_by_id: @coach.user_id) : scope.where(requested_by_id: @coach.user_id)
      cancelled = items.filter_map(&:lesson).map(&:id)
      scope.to_a.reject { cancelled.include?(_1.lesson_id) || another_time_left?(_1) }
    end

    def another_time_left?(request)
      request.several_times? && request.times.any? do |time|
        !(time.starts_at < day_end && time.ends_at > day_start) && Reschedules::Answer.free?(request, time, request.lesson, now: @now)
      end
    end

    def day_start = @starts_on.in_time_zone

    # The start of the day after the last, so the whole of the last day is in.
    def day_end = (@ends_on + 1).in_time_zone

    # Nothing that has started is touched, even on the first day. A series week that starts the evening
    # before and runs past midnight overlaps the first day, so the search starts a day early.
    def from = [ day_start - 1.day, @now ].max

    def in_dates(lessons)
      lessons.where("starts_at < ? AND ends_at > ?", day_end, day_start).where("starts_at > ?", @now)
    end

    def lesson_items
      lessons = in_dates(Lesson.where(coach_profile: @coach, status: %w[confirmed waiting_for_student]).where.not(payer_id: nil))
                      .includes(:learner, :payer, :cancellation, :weather_report, :reschedule_requests, recurring_series: %i[series_periods series_weeks])
      lessons.map do |lesson|
        series = lesson.recurring_series if lesson.recurring_series&.status == "active"
        Item.new(lesson: lesson, series: series, learner: lesson.learner, payer: lesson.payer, starts_at: lesson.starts_at,
                 ends_at: lesson.ends_at, usual_starts_at: lesson.series_usual_starts_at,
                 payment: Lessons::Payment.new(lesson, now: @now),
                 decision: Cancellations::Rules.decide(lesson: lesson, kind: "coach_holiday", now: @now))
      end
    end

    # The weeks of every active series that fall in the dates and have no lesson (made, moved away or
    # cancelled); a week already skipped is not one.
    def week_items
      weeks_of = RecurringSeries.where(coach_profile: @coach, status: "active").includes(:learner, :payer, :series_periods, :series_weeks).index_with do |series|
        Series::Occurrences.new(series).between(from, day_end).select { _1.ends_at > day_start }
                           .reject { _1.status == "skipped" || _1.starts_at <= @now }
      end
      made = Series::Occurrences.lessons_for_all(weeks_of)
      weeks_of.flat_map do |series, weeks|
        weeks.reject { made.key?([ series.id, _1.usual_starts_at ]) }.map do |week|
          Item.new(series: series, learner: series.learner, payer: series.payer, starts_at: week.starts_at, ends_at: week.ends_at,
                   usual_starts_at: week.usual_starts_at)
        end
      end
    end

    # Each class as its Schedule card, with what happens to it.
    def class_entries
      classes.map do |group_class|
        joined = class_joined[group_class.id]
        late = late_classes.include?(group_class)
        GroupClasses::Card.call(group_class, joined, now: @now).merge(within_24_hours: late, outcome: HolidayLines.group_class(joined, point: late))
      end
    end

    def lesson_entry(item)
      return { lesson: not_made_card(item), within_24_hours: false, outcome: [ HolidayLines::SKIPPED_WEEK ] } unless item.lesson

      # A lesson link the student hasn't accepted gives no point, however near it is.
      point = item.decision.penalty_reason.present?
      within = item.decision.within_24_hours
      penalty = point ? HolidayLines::POINT : (HolidayLines::NO_POINT if mixed_notice? && !within)
      { lesson: LessonCard.call(item.lesson), within_24_hours: point,
        outcome: [ HolidayLines.money(item.payment, within_24_hours: within), penalty ].compact }
    end

    # The card of a series week that has no lesson yet: the lesson it would be.
    def not_made_card(item)
      LessonCard.card(id: nil, starts_at: item.starts_at, ends_at: item.ends_at, learner: item.learner, payer: item.payer,
                      location_name: item.series.location_name, location_detail: item.series.location_detail, private_note: nil, status: "confirmed", late_cancellation: false,
                      series: { weekday: Series::Occurrences.new(item.series).pattern_start(item.usual_starts_at).to_date.cwday }, reschedule: nil)
    end

    def made = items.select(&:lesson)

    # Every hold and credit the lines ask about, read at once (Lessons::Payment#hold_placed? and #freed read one lesson's).
    def read_holds
      by_card = made.select { _1.payment.card_cents.positive? }.map(&:lesson)
      ActiveRecord::Associations::Preloader.new(records: by_card, associations: :card_payments).call
      ActiveRecord::Associations::Preloader.new(records: made.map(&:lesson), associations: { credit_uses: Credits::FREED_READS }).call
    end

    # Lessons on both sides of the 24-hour line, one of which gives a point.
    def mixed_notice?
      made.any? { _1.decision.penalty_reason } && made.any? { !_1.decision.within_24_hours }
    end

    def what_happens
      penalty = HolidayLines::ALL_FAR if made.any? && made.none? { _1.decision.within_24_hours } && late_classes.empty?
      payers = made.map(&:payer).uniq
      connected = CalendarConnection.where(user: payers).distinct.pluck(:user_id)
      payers = payers.select { connected.include?(_1.id) }
      calendar = Copy.calendar_line(coach_connected: @coach.user.calendar_connections.exists?, plural: true,
                                    students: payers.map(&:name), google: CalendarConnection.all_google?([ @coach.user, *payers ]))
      [ penalty, (calendar if made.any?), HolidayLines.blocked(@starts_on, @ends_on), *later_class_lines ].compact
    end

    # The weekly classes with a week in the dates that isn't made yet, so it isn't among the classes.
    def later_class_lines
      GroupClassSeries.where(coach_profile: @coach, status: "active").order(:created_at, :id).filter_map do |series|
        days = ([ @starts_on, series.weeks_created_until&.next_day ].compact.max..@ends_on).select { series.runs_on?(_1) }
        HolidayLines.later_classes(series.shown_title, days) if days.any?
      end
    end

    def name(row)
      own?(row) ? row.payer.name : "#{row.payer.name}, for #{row.learner.name}"
    end

    def own?(row) = row.learner.user_id == row.payer.id

    def line(row)
      HolidayLines.student(kind: row.kind, date: row.date, learner_name: row.learner.name, own: own?(row))
    end

    # When this learner's lessons resume: the first date after the holiday of a series that lost a week
    # (not a week skipped for another reason), else the learner's next lesson with the coach after it.
    def resumes(learner, group)
      series = group.filter_map(&:series).uniq
      if series.any?
        date = series.filter_map { first_week_after(_1) }.min
        return { kind: :resume, date: date } if date
      end
      starts_at = next_lessons[learner.id]
      starts_at ? { kind: :carry_on, date: starts_at.in_time_zone.to_date } : { kind: nil, date: nil }
    end

    # { learner id => the start of their first lesson after the holiday }
    def next_lessons
      @next_lessons ||= Lesson.where(coach_profile: @coach, learner: items.map(&:learner).uniq, status: %w[confirmed waiting_for_student])
                              .where("starts_at >= ?", day_end).group(:learner_id).minimum(:starts_at)
    end

    def first_week_after(series)
      week = Series::Occurrences.new(series).between(day_end, day_end + LOOKAHEAD).find { _1.status != "skipped" }
      week&.starts_at&.in_time_zone&.to_date
    end
  end
end
