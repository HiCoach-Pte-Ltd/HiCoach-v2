module Requests
  # When the coach takes a time, every other request waiting for it is declined (spec, "Booking a
  # lesson" and "Coach journeys: rules decided 6 Dec 2026"): no penalty point, the hold is released
  # or the reserved credit goes back, and the payer is told straight away with the time they wanted
  # (Notify time_taken), from which the student side shows the coach's other open times.
  #   a waiting booking            declined, with a Cancellation another_booking_accepted
  #   a waiting series request     declined whole, when any of its weeks overlaps the time
  #   a waiting reschedule request declined when its new time overlaps; its lesson stays. The
  #                                coach's own proposal is withdrawn the same way, but the student is
  #                                told reschedule_withdrawn and it is not counted as a declined request
  #   a lesson waiting for the student (a lesson link) cancelled, another_booking_accepted
  # Competing means sharing at least a minute (Overlap). Call it inside CoachLock.with.
  module DeclineCompeting
    # except: the request being accepted (a Lesson, RecurringSeries or RescheduleRequest), or a list
    # of records to leave alone (an accepted reschedule request and the lesson it moves).
    # Returns the names of the learners whose requests were declined, each once.
    def self.call(coach_profile, starts_at:, ends_at:, except:, now:)
      decline(coach_profile, TimeWanted.new(starts_at, ends_at), Array(except), now)
    end

    # The same for an accepted series: every request waiting for a time that shares a minute with any
    # of the series' weeks from now on (not a skipped one, whatever the reason) is declined. except:
    # the series and its lessons. usual_dates: only the weeks whose usual date is in this range (a
    # series change: the weeks it moved), else every week.
    def self.for_series(coach_profile, series, except:, now:, usual_dates: nil)
      occurrences = Series::Occurrences.new(series)
      occurrences = WeeksIn.new(occurrences, usual_dates) if usual_dates
      decline(coach_profile, SeriesWanted.new(occurrences, now), Array(except), now)
    end

    # A series' weeks limited to those whose usual date is in a range, answering what Series::Clash
    # asks of Series::Occurrences.
    class WeeksIn
      def initialize(occurrences, usual_dates)
        @occurrences = occurrences
        @usual_dates = usual_dates
      end

      def settled_on = @occurrences.settled_on

      def between(from_time, to_time)
        @occurrences.between(from_time, to_time).select { @usual_dates.cover?(_1.usual_starts_at.in_time_zone.to_date) }
      end

      def at(starts_at, ends_at)
        between(starts_at - 1.day, ends_at)
          .select { Overlap.overlaps?(_1.starts_at, _1.ends_at, starts_at, ends_at) }
          .min_by { _1.status == "skipped" ? 1 : 0 }
      end
    end

    # A single time taken.
    TimeWanted = Struct.new(:starts_at, :ends_at) do
      def lessons(scope)
        scope.where("starts_at < ? AND ends_at > ?", ends_at, starts_at)
             .select { Overlap.overlaps?(_1.starts_at, _1.ends_at, starts_at, ends_at) }
      end

      def reschedules(scope)
        scope.where("new_starts_at < ? AND new_ends_at > ?", ends_at, starts_at)
             .select { Overlap.overlaps?(_1.new_starts_at, _1.new_ends_at, starts_at, ends_at) }
      end

      # The other series' week that wants the time, or nil.
      def week_of(occurrences)
        Series::Clash.week_at(occurrences, starts_at, ends_at)
      end
    end

    # Every week of a series from now on.
    SeriesWanted = Struct.new(:occurrences, :now) do
      def lessons(scope)
        scope.where("ends_at > ?", now).select { Series::Clash.week_at(occurrences, _1.starts_at, _1.ends_at) }
      end

      def reschedules(scope)
        scope.where("new_ends_at > ?", now).select { Series::Clash.week_at(occurrences, _1.new_starts_at, _1.new_ends_at) }
      end

      def week_of(other)
        Series::Clash.first_shared_week(occurrences, other, from: now)
      end
    end

    def self.decline(coach_profile, wanted, except, now)
      CoachLock.with(coach_profile) do
        told = bookings(coach_profile, wanted, except, now) +
               series(coach_profile, wanted, except, now) +
               reschedules(coach_profile, wanted, except, now) +
               lesson_links(coach_profile, wanted, except, now)
        told.uniq
      end
    end

    def self.bookings(coach_profile, wanted, except, now)
      overlapping(Coach::Requests.waiting_bookings(coach_profile), wanted, except).map do |lesson|
        close(lesson, "declined", now)
        tell(lesson.payer, lesson: lesson, starts_at: lesson.starts_at, ends_at: lesson.ends_at)
        lesson.learner.name
      end
    end

    def self.series(coach_profile, wanted, except, now)
      Coach::Requests.waiting_series(coach_profile).includes(:learner, :payer, :series_periods, :series_weeks).filter_map do |series|
        next if except.include?(series)

        occurrence = wanted.week_of(Series::Occurrences.new(series))
        next unless occurrence

        series.update!(status: "declined")
        series.lessons.waiting_for_coach.each { close(_1, "declined", now) }
        tell(series.payer, series: series, starts_at: occurrence.starts_at, ends_at: occurrence.ends_at)
        series.learner.name
      end
    end

    def self.reschedules(coach_profile, wanted, except, now)
      scope = Coach::Requests.waiting_reschedules_all_sides(coach_profile).includes(lesson: %i[learner payer])
      wanted.reschedules(scope).filter_map do |request|
        next if except.include?(request)

        request.update!(status: "declined", answered_at: now)
        coach_proposal = request.requested_by_id == coach_profile.user_id
        tell(request.lesson.payer, lesson: request.lesson, starts_at: request.new_starts_at, ends_at: request.new_ends_at,
                                   kind: coach_proposal ? "reschedule_withdrawn" : "time_taken")
        request.lesson.learner.name unless coach_proposal
      end
    end

    def self.lesson_links(coach_profile, wanted, except, now)
      overlapping(Lesson.where(coach_profile: coach_profile, status: "waiting_for_student"), wanted, except).map do |lesson|
        close(lesson, "cancelled", now)
        tell(lesson.payer, lesson: lesson, starts_at: lesson.starts_at, ends_at: lesson.ends_at)
        lesson.learner.name
      end
    end

    def self.overlapping(lessons, wanted, except)
      wanted.lessons(lessons.includes(:learner, :payer)).reject { except.include?(_1) }
    end

    def self.close(lesson, status, now)
      decision = Cancellations::Rules.decide(lesson: lesson, kind: "another_booking_accepted", now: now)
      Cancellation.create!(lesson: lesson, reason: decision.reason, inside_window: decision.inside_window, cancelled_at: now)
      lesson.update!(status: status)
    end

    def self.tell(payer, starts_at:, ends_at:, lesson: nil, series: nil, kind: "time_taken")
      Notify.record(user: payer, kind: kind, lesson: lesson, series: series,
                    data: { starts_at: starts_at.in_time_zone.iso8601, ends_at: ends_at.in_time_zone.iso8601 })
    end

    private_class_method :decline, :bookings, :series, :reschedules, :lesson_links, :overlapping, :close, :tell
  end
end
