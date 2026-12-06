module Requests
  # The coach accepts a series request once, not each lesson (spec, "Recurring lessons"). The series
  # becomes active and holds its weekly time in every future week; its lessons are created 4 weeks
  # ahead at once (Series::Extend), each knowing its week (series_usual_starts_at).
  #   - A week whose time a confirmed lesson already takes (a one-off confirmed before the series
  #     existed) is skipped, in any week ahead, not only the 4 created: the student is told
  #     (week_skipped) and the dates are returned (skipped_dates, usual dates).
  #   - Every other request waiting for a time that shares a minute with any week from now on is
  #     declined (DeclineCompeting.for_series), and a lesson link there closes; neither skips a week.
  #   - A week in a coach or student holiday is skipped by Extend, as any series week is.
  # Refused when the series isn't waiting (a second call changes nothing), at or after its first
  # lesson's answer deadline, or when another active series holds the time in any week.
  class AcceptSeries
    Result = Data.define(:series, :lessons, :skipped_dates, :declined_names)

    def initialize(coach_profile, series, now:)
      @coach = coach_profile
      @series = series
      @now = now
    end

    def call
      CoachLock.with(@coach) do
        @series.reload
        Answering.refuse("not_waiting") unless Coach::Requests.waiting_series(@coach).exists?(id: @series.id)
        Answering.refuse_if_late!(@series.answer_by, @now)
        refuse_if_held!

        @series.update!(status: "active")
        skipped = skip_taken_weeks
        confirmed = confirm_own_waiting_lessons
        @series.reload
        declined = DeclineCompeting.for_series(@coach, @series, except: [ @series, *@series.lessons ], now: @now)
        made = Series::Extend.new(@series, now: @now).call
        tell_payer(skipped)

        Result.new(series: @series.reload, lessons: (confirmed + made).sort_by(&:starts_at),
                   skipped_dates: skipped.map { _1.to_date.iso8601 }, declined_names: declined)
      end
    end

    private

    def occurrences
      Series::Occurrences.new(@series)
    end

    # Another active series holds a week's time (Series::Holds: beyond its created weeks; inside
    # them, its confirmed lessons skip the week instead). Weeks are checked until every series
    # involved has settled into its weekly pattern.
    def refuse_if_held!
      others = RecurringSeries.where(coach_profile: @coach, status: "active").where.not(id: @series.id)
                              .includes(:series_periods, :series_weeks)
      last = ([ occurrences.settled_on, @now.in_time_zone.to_date ] +
              others.flat_map { [ Series::Occurrences.new(_1).settled_on, _1.lessons_created_until ] }.compact).max +
             Series::Clash::SETTLED_MARGIN_DAYS
      occurrences.between(@now, last.in_time_zone).each do |week|
        next if week.status == "skipped"

        holder = Series::Holds.holder(@coach, week.starts_at, week.ends_at, except: @series.id)
        raise Refused.new("held_by_series", Copy.held_by_series(holder)) if holder
      end
    end

    # The usual starts of the weeks skipped because a confirmed lesson is at their time.
    def skip_taken_weeks
      Lesson.where(coach_profile: @coach, status: "confirmed").where("ends_at > ?", @now).order(:starts_at)
            .each_with_object([]) do |lesson, skipped|
        week = Series::Clash.week_at(occurrences, lesson.starts_at, lesson.ends_at)
        next unless week && week.starts_at > @now

        Series::SkipWeek.call(@series, usual_starts_at: week.usual_starts_at, reason: "taken", now: @now)
        @series.reload
        skipped << week.usual_starts_at
      end
    end

    # Lessons already made with the request (each knows its week) are confirmed with it.
    def confirm_own_waiting_lessons
      @series.lessons.waiting_for_coach.order(:starts_at).each { _1.update!(status: "confirmed") }.to_a
    end

    def tell_payer(skipped)
      Notify.record(user: @series.payer, kind: "series_accepted", series: @series,
                    data: { starts_at: @series.first_starts_at.iso8601,
                            skipped_dates: skipped.map { _1.to_date.iso8601 } })
    end
  end
end
