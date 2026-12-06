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
      except = Array(except)
      CoachLock.with(coach_profile) do
        told = bookings(coach_profile, starts_at, ends_at, except, now) +
               series(coach_profile, starts_at, ends_at, except, now) +
               reschedules(coach_profile, starts_at, ends_at, except, now) +
               lesson_links(coach_profile, starts_at, ends_at, except, now)
        told.uniq
      end
    end

    def self.bookings(coach_profile, starts_at, ends_at, except, now)
      overlapping(Coach::Requests.waiting_bookings(coach_profile), starts_at, ends_at, except).map do |lesson|
        close(lesson, "declined", now)
        tell(lesson.payer, lesson: lesson, starts_at: lesson.starts_at, ends_at: lesson.ends_at)
        lesson.learner.name
      end
    end

    def self.series(coach_profile, starts_at, ends_at, except, now)
      Coach::Requests.waiting_series(coach_profile).includes(:learner, :payer, :series_periods, :series_weeks).filter_map do |series|
        next if except.include?(series)

        occurrence = Series::Occurrences.new(series).at(starts_at, ends_at)
        next unless occurrence && occurrence.status != "skipped"

        series.update!(status: "declined")
        series.lessons.waiting_for_coach.each { close(_1, "declined", now) }
        tell(series.payer, series: series, starts_at: occurrence.starts_at, ends_at: occurrence.ends_at)
        series.learner.name
      end
    end

    def self.reschedules(coach_profile, starts_at, ends_at, except, now)
      Coach::Requests.waiting_reschedules_all_sides(coach_profile)
                     .where("new_starts_at < ? AND new_ends_at > ?", ends_at, starts_at)
                     .includes(lesson: %i[learner payer]).filter_map do |request|
        next if except.include?(request) || !Overlap.overlaps?(request.new_starts_at, request.new_ends_at, starts_at, ends_at)

        request.update!(status: "declined", answered_at: now)
        coach_proposal = request.requested_by_id == coach_profile.user_id
        tell(request.lesson.payer, lesson: request.lesson, starts_at: request.new_starts_at, ends_at: request.new_ends_at,
                                   kind: coach_proposal ? "reschedule_withdrawn" : "time_taken")
        request.lesson.learner.name unless coach_proposal
      end
    end

    def self.lesson_links(coach_profile, starts_at, ends_at, except, now)
      overlapping(Lesson.where(coach_profile: coach_profile, status: "waiting_for_student"), starts_at, ends_at, except).map do |lesson|
        close(lesson, "cancelled", now)
        tell(lesson.payer, lesson: lesson, starts_at: lesson.starts_at, ends_at: lesson.ends_at)
        lesson.learner.name
      end
    end

    def self.overlapping(lessons, starts_at, ends_at, except)
      lessons.where("starts_at < ? AND ends_at > ?", ends_at, starts_at).includes(:learner, :payer)
             .select { !except.include?(_1) && Overlap.overlaps?(_1.starts_at, _1.ends_at, starts_at, ends_at) }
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

    private_class_method :bookings, :series, :reschedules, :lesson_links, :overlapping, :close, :tell
  end
end
