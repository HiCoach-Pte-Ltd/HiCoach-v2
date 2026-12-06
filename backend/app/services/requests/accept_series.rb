module Requests
  # The coach accepts a series request once, not each lesson (spec, "Recurring lessons"). The series
  # becomes active and holds its weekly time in every future week; its lessons are created 4 weeks
  # ahead at once (Series::Extend), each knowing its week (series_usual_starts_at).
  #   - A week whose time a confirmed lesson already takes (a one-off confirmed before the series
  #     existed) is skipped, in any week ahead, not only the 4 created: the student is told
  #     (week_skipped) and the dates are returned (skipped_dates, usual dates).
  #   - A lesson link waiting for the student at a week's time closes; it does not skip the week.
  #   - A week in a coach or student holiday is skipped by Extend, as any series week is.
  #   - Every other request waiting for a time that shares a minute with a week from now on that
  #     still happens (not skipped, for any reason) is declined (DeclineCompeting.for_series).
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
        # A lesson link at a week's time closes and never skips the week (Extend would count it as
        # taken); then Extend skips the holiday weeks it creates; then the waiting requests are declined
        # against the weeks that still happen.
        except = [ @series, *@series.reload.lessons ]
        links_closed = DeclineCompeting.for_series(@coach, @series, except: except, now: @now, only: %i[lesson_links])
        made = Series::Extend.new(@series, now: @now).call
        declined = DeclineCompeting.for_series(@coach, @series.reload, except: except, now: @now,
                                                                       only: %i[bookings series reschedules])
        declined = (links_closed + declined).uniq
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
    # involved has settled into its weekly pattern; the other series are read once.
    def refuse_if_held!
      checker = Series::Holds.checker(@coach, except: @series.id)
      last = [ occurrences.settled_on, @now.in_time_zone.to_date, checker.settled_on ].compact.max +
             Series::Clash::SETTLED_MARGIN_DAYS
      occurrences.between(@now, last.in_time_zone).each do |week|
        next if week.status == "skipped"

        holder = checker.holder(week.starts_at, week.ends_at)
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

    # Told with the first week that happens (not a skipped one; nil if none does) and the weeks skipped
    # because a lesson is there already.
    def tell_payer(skipped)
      weeks = occurrences
      first = weeks.between(@now, (weeks.settled_on + Series::Clash::SETTLED_MARGIN_DAYS).in_time_zone)
                   .find { _1.status != "skipped" }
      Notify.record(user: @series.payer, kind: "series_accepted", series: @series,
                    data: { starts_at: first&.starts_at&.iso8601, skipped_dates: skipped.map { _1.to_date.iso8601 } })
    end
  end
end
