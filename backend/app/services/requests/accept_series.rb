module Requests
  # The coach accepts a series request once, not each lesson (spec, "Recurring lessons"). The series
  # becomes active and holds its weekly time in every future week; its lessons are created 4 weeks
  # ahead at once (Series::Extend), each knowing its week (series_usual_starts_at).
  #   - A week whose time a confirmed lesson already takes (a one-off confirmed before the series
  #     existed), or a group class with a student in it, is skipped, in any week ahead, not only the 4 created: the student is told
  #     (week_skipped) and the dates are returned (skipped_dates, usual dates).
  #   - A week in a coach or student holiday is skipped by Extend, as any series week is; a lesson
  #     link waiting for the student does not skip a week.
  #   - Every other request waiting for a time that shares a minute with a week from now on that
  #     still happens (not skipped, for any reason) is declined, and a lesson link there closes
  #     (DeclineCompeting.for_series). One in a skipped week stays.
  #   - A week whose time another active series holds for a while only, because that series was
  #     moved onto it for a period or for one week (a confirmed move; a move still waiting holds
  #     nothing), is skipped the same way, and its date is in skipped_dates too (spec, 7 Dec 2026).
  #   - A weekly group class whose first date is still ahead and that has the series' time (spec,
  #     "Weekly classes", 8 Dec 2026) ends the series the week before the class's first one
  #     (RecurringSeries#ends_on): it runs in the weeks before, and the student is told the dates
  #     and how many lessons that is (ending, Series::Ending).
  # Refused when the series isn't waiting (a second call changes nothing), at or after its first
  # lesson's answer deadline, when another active series holds the time for good (the two weekly
  # times still meet once every series is back in its weekly pattern), or when a weekly group class
  # has its time with no room before it: the class has started by the series' first week, or fewer
  # than two weeks come before it (held_by_class).
  #
  # A request that asks for a weekly group class becomes that class (GroupClasses::FromRequest), by the
  # rules for a weekly class the coach makes: its first week must be free.
  #
  # from_link: the student confirms a series lesson link (LessonLinks::Confirm), which runs the same
  # steps: the series must be waiting for the student, there is no answer deadline (the link closes
  # at its first lesson's end), its lessons waiting for the student are confirmed, and the payer
  # isn't told (they confirmed it themselves; the coach is told instead).
  class AcceptSeries
    # ending: a Series::Ending::Summary when the series has an end date, else nil.
    Result = Data.define(:series, :lessons, :skipped_dates, :declined_names, :ending)

    def initialize(coach_profile, series, now:, from_link: false)
      @coach = coach_profile
      @series = series
      @now = now
      @from_link = from_link
    end

    def call
      CoachLock.with(@coach) do
        @series.reload
        refuse_unless_waiting!
        NoticeList.answered(@coach, "series_requested", @series, now: @now) unless @from_link
        # The coach can't accept a request from someone whose account has since been switched off.
        Identity::Access.check_people!(@series.payer, @series.learner&.user) unless @from_link
        next start_class if @series.for_class?

        stop_before_weekly_class!
        held = held_weeks!

        @series.update!(status: "active")
        CoachStudent.join!(@coach, payer: @series.payer, learner: @series.learner, on: @now.in_time_zone.to_date)
        skipped = (skip_weeks(held) + skip_taken_weeks).uniq.sort
        confirmed = confirm_own_waiting_lessons
        # Extend skips the holiday weeks (a lesson link doesn't take a week here); then every request
        # waiting for a week that still happens is declined, and a lesson link there closes.
        made = Series::Extend.new(@series, now: @now, links_take_time: false).call
        @series.reload
        declined = DeclineCompeting.for_series(@coach, @series, except: [ @series, *@series.lessons ], now: @now)
        ending = Series::Ending.summary(@series, from: @now)
        tell_payer(skipped, ending) unless @from_link
        tell_other_parents

        Result.new(series: @series.reload, lessons: (confirmed + made).sort_by(&:starts_at),
                   skipped_dates: skipped.map { _1.to_date.iso8601 }, declined_names: declined, ending: ending)
      end
    end

    # One notice, with every week of the first four that is skipped, the holidays' too.
    def tell_other_parents
      lesson = @series.lessons.where(status: "confirmed").where("starts_at > ?", @now).order(:starts_at).first or return
      skipped = @series.series_weeks.where(status: "skipped").where("usual_starts_at > ?", @now).order(:usual_starts_at).pluck(:usual_starts_at)
      OtherParents.tell_of("booked", lesson, weekly: true, skipped_dates: skipped.map { _1.in_time_zone.to_date.iso8601 })
    end

    # The weeks whose lessons accepting makes at once (Series::Extend::AHEAD_DAYS), found by the same steps, with
    # nothing saved and nobody told: for a request that isn't sent yet (Requests::Book#first_weeks_renewals).
    # Raises Refused where a weekly class or another weekly lesson has the time. holds and classes: what the coach's
    # weekly lessons and classes hold (Series::Holds.checker, GroupClasses::WeeklyHolds.checker), read once by a caller
    # that asks about several weekly times.
    def first_weeks(holds:, classes:)
      @holds = holds
      @classes = classes
      stop_before_weekly_class!
      held = held_weeks!.map(&:usual_starts_at)
      Series::Extend.new(@series, now: @now, links_take_time: false).weeks_to_make.reject { held.include?(_1.usual_starts_at) }
    end

    private

    def refuse_unless_waiting!
      if @from_link
        Answering.refuse("not_waiting") unless @series.status == "waiting_for_student"
      else
        Answering.refuse("not_waiting") unless Coach::Requests.waiting_series(@coach).exists?(id: @series.id)
        Answering.refuse_if_late!(@series.answer_by, @now)
      end
    end

    def start_class
      made = GroupClasses::FromRequest.weekly(@series, now: @now)
      skipped = made.skipped_on.map(&:iso8601)
      Notify.record(user: @series.payer, kind: "series_accepted", series: @series,
                    data: { starts_at: made.made.starts_at.in_time_zone.iso8601, skipped_dates: skipped, group_class_id: made.made.id })
      OtherParents.tell_of_class("booked", made.made, [ OtherParents.place(made.made, learner: @series.learner, payer: @series.payer) ], weekly: true)
      Result.new(series: @series, lessons: [], skipped_dates: skipped, declined_names: made.declined_names, ending: nil)
    end

    def occurrences
      Series::Occurrences.new(@series)
    end

    # A weekly class with the series' time ends the series the week before the class's first one,
    # or refuses it, naming the class, when there is no room before it. The end date is saved when
    # the series becomes active.
    def stop_before_weekly_class!
      stop = Series::Clash.stop_for_class(@coach, occurrences, from: @now, checker: @classes || GroupClasses::WeeklyHolds.checker(@coach))
      return unless stop
      raise Refused.new("held_by_class", Copy.held_by_class(stop.class_series)) unless stop.ends_on

      @series.ends_on = stop.ends_on
    end

    # A period or a moved week can put a week up to this many days after its usual date, so the weekly
    # patterns are all back to normal from this long after the last change (SeriesPeriod::MAX_OFFSET_MINUTES).
    PATTERN_BACK_DAYS = 8

    # The weeks whose time another active series holds (Series::Holds: beyond its created weeks; inside
    # them, its confirmed lessons skip the week instead). Weeks are checked until every series involved
    # has settled into its weekly pattern; the other series are read once. A week still held once every
    # pattern is back to normal is held for good: the request is refused, naming the series. Otherwise
    # the weeks held on the way there (the other series moved for a period, or for one week) are
    # returned, to be skipped.
    def held_weeks!
      checker = @holds || Series::Holds.checker(@coach, except: @series.id)
      settled = [ occurrences.settled_on, @now.in_time_zone.to_date, checker.settled_on ].compact.max
      for_good_from = (settled + PATTERN_BACK_DAYS).in_time_zone
      last = settled + Series::Clash::SETTLED_MARGIN_DAYS
      occurrences.between(@now, last.in_time_zone).select do |week|
        next false if week.status == "skipped"

        holder, held = checker.held(week.starts_at, week.ends_at)
        raise Refused.new("held_by_series", Copy.held_every_week(holder, held.starts_at)) if holder && week.starts_at >= for_good_from
        holder
      end
    end

    # Skips the weeks another series holds for a while; returns their usual starts.
    def skip_weeks(weeks)
      weeks.each { Series::SkipWeek.call(@series, usual_starts_at: _1.usual_starts_at, reason: "taken", now: @now) }
      @series.reload
      weeks.map(&:usual_starts_at)
    end

    # The usual starts of the weeks skipped because a confirmed lesson is at their time.
    def skip_taken_weeks
      booked = Lesson.where(coach_profile: @coach, status: "confirmed").where("ends_at > ?", @now).to_a +
               GroupClass.holding_time.where(coach_profile: @coach).where("ends_at > ?", @now).to_a
      booked.sort_by(&:starts_at).each_with_object([]) do |lesson, skipped|
        week = Series::Clash.week_at(occurrences, lesson.starts_at, lesson.ends_at)
        next unless week && week.starts_at > @now

        Series::SkipWeek.call(@series, usual_starts_at: week.usual_starts_at, reason: "taken", now: @now)
        @series.reload
        skipped << week.usual_starts_at
      end
    end

    # Lessons already made with the request (each knows its week) are confirmed with it.
    def confirm_own_waiting_lessons
      waiting = @from_link ? @series.lessons.where(status: "waiting_for_student") : @series.lessons.waiting_for_coach
      waiting.order(:starts_at).each { _1.update!(status: "confirmed") }.to_a
    end

    # Told with the first week that happens (not a skipped one; nil if none does) and the dates of the
    # weeks skipped because a lesson, or another series for a while, is there already.
    # A series that stops for a weekly class also says its last lesson, how many lessons it has and
    # when the class starts (last_at, lessons, class_from).
    def tell_payer(skipped, ending)
      weeks = occurrences
      first = weeks.between(@now, (weeks.settled_on + Series::Clash::SETTLED_MARGIN_DAYS).in_time_zone)
                   .find { _1.status != "skipped" }
      data = { starts_at: first&.starts_at&.iso8601, skipped_dates: skipped.map { _1.to_date.iso8601 } }
      if ending
        data.merge!(last_at: ending.last_at.iso8601, lessons: ending.lessons, class_from: ending.class_from&.iso8601,
                    line: Copy.series_ends("#{Emails.whose(@series.learner, @series.payer).upcase_first} weekly lesson", ending, whose: "#{Copy.first_name(@coach.user.name)}'s"))
      end
      Notify.record(user: @series.payer, kind: "series_accepted", series: @series, data: data)
    end
  end
end
