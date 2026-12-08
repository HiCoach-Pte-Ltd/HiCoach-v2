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
  # Refused when the series isn't waiting (a second call changes nothing), at or after its first
  # lesson's answer deadline, when another active series holds the time for good (the two weekly
  # times still meet once every series is back in its weekly pattern), or when a weekly group class
  # has a class at any of its weeks to come (held_by_class; spec, "Weekly classes", 8 Dec 2026).
  #
  # from_link: the student confirms a series lesson link (LessonLinks::Confirm), which runs the same
  # steps: the series must be waiting for the student, there is no answer deadline (the link closes
  # at its first lesson's end), its lessons waiting for the student are confirmed, and the payer
  # isn't told (they confirmed it themselves; the coach is told instead).
  class AcceptSeries
    Result = Data.define(:series, :lessons, :skipped_dates, :declined_names)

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
        refuse_if_weekly_class!
        held = held_weeks!

        @series.update!(status: "active")
        skipped = (skip_weeks(held) + skip_taken_weeks).uniq.sort
        confirmed = confirm_own_waiting_lessons
        # Extend skips the holiday weeks (a lesson link doesn't take a week here); then every request
        # waiting for a week that still happens is declined, and a lesson link there closes.
        made = Series::Extend.new(@series, now: @now, links_take_time: false).call
        @series.reload
        declined = DeclineCompeting.for_series(@coach, @series, except: [ @series, *@series.lessons ], now: @now)
        tell_payer(skipped) unless @from_link

        Result.new(series: @series.reload, lessons: (confirmed + made).sort_by(&:starts_at),
                   skipped_dates: skipped.map { _1.to_date.iso8601 }, declined_names: declined)
      end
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

    def occurrences
      Series::Occurrences.new(@series)
    end

    # A weekly class at any week of the series still to come refuses it outright, naming the class.
    def refuse_if_weekly_class!
      class_series = Series::Clash.weekly_class(@coach, occurrences, from: @now)
      raise Refused.new("held_by_class", Copy.held_by_class(class_series)) if class_series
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
      checker = Series::Holds.checker(@coach, except: @series.id)
      settled = [ occurrences.settled_on, @now.in_time_zone.to_date, checker.settled_on ].compact.max
      for_good_from = (settled + PATTERN_BACK_DAYS).in_time_zone
      last = settled + Series::Clash::SETTLED_MARGIN_DAYS
      occurrences.between(@now, last.in_time_zone).select do |week|
        next false if week.status == "skipped"

        holder = checker.holder(week.starts_at, week.ends_at)
        raise Refused.new("held_by_series", Copy.held_by_series(holder)) if holder && week.starts_at >= for_good_from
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
    def tell_payer(skipped)
      weeks = occurrences
      first = weeks.between(@now, (weeks.settled_on + Series::Clash::SETTLED_MARGIN_DAYS).in_time_zone)
                   .find { _1.status != "skipped" }
      Notify.record(user: @series.payer, kind: "series_accepted", series: @series,
                    data: { starts_at: first&.starts_at&.iso8601, skipped_dates: skipped.map { _1.to_date.iso8601 } })
    end
  end
end
