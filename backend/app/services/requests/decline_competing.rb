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
  #   a lesson waiting for the student (a lesson link) closed whole (LessonLinks::Close), and the coach
  #                                is told (link_taken)
  # A reschedule request offering several times (decided 7 Dec 2026) competes at each of them, but is
  # declined only when none of its times can still be picked (Reschedules::Answer.free?); otherwise
  # the time taken shows as "No longer free" and the others stay on offer. A booking offering several
  # times (another time for a skipped week) is treated the same way (AcceptBooking.free?).
  # A one-off class nobody is in doesn't hold its time: it closes, and the coach is told (GroupClasses::TimeTaken). Whoever
  # left it late pays nothing then (GroupClasses::LateCancel.free).
  # Competing means sharing at least a minute (Overlap). Call it inside CoachLock.with.
  module DeclineCompeting
    # except: the request being accepted (a Lesson, RecurringSeries or RescheduleRequest), the class made from it, or a list
    # of records to leave alone (an accepted reschedule request and the lesson it moves).
    # Returns the names of the people told their request was declined (the payers: for a child's
    # lesson, the parent), each once.
    def self.call(coach_profile, starts_at:, ends_at:, except:, now:)
      decline(coach_profile, TimeWanted.new(starts_at, ends_at), Array(except), now)
    end

    # The same for an accepted series: every request waiting for a time that shares a minute with any
    # of the series' weeks from now on (not a skipped one, whatever the reason) is declined. except:
    # the series and its lessons. usual_dates: only the weeks whose usual date is in this range (a
    # series change: the weeks it moved), else every week.
    def self.for_series(coach_profile, series, except:, now:, usual_dates: nil)
      occurrences = Series::Occurrences.new(series)
      occurrences = Series::WeeksIn.new(occurrences, usual_dates) if usual_dates
      decline(coach_profile, SeriesWanted.new(occurrences, now), Array(except), now)
    end

    # Only the classes nobody is in at a time that is taken, for what takes a time without declining the requests for it:
    # a week the daily jobs make (Series::Extend, GroupClasses::ExtendWeekly), a lesson that is back on after a holiday,
    # and a weekly lesson staff make longer.
    def self.close_classes(coach_profile, starts_at:, ends_at:, now:)
      CoachLock.with(coach_profile) { empty_classes(coach_profile, TimeWanted.new(starts_at, ends_at), [], now) }
    end

    # The names of the people whose request call would decline, changing nothing, for a form to say
    # first. A lesson link that would close isn't named: the coach is told of it on its own (link_taken).
    # shortcut: a request offering several times is left out, since it is only declined when none of
    # them is left; count it when coaches are surprised by one.
    def self.asking(coach_profile, starts_at:, ends_at:, except: [])
      names(coach_profile, TimeWanted.new(starts_at, ends_at), except)
    end

    # The same for for_series. series can be one not saved yet.
    # shortcut: a week that will be skipped as taken still counts; leave those out when a coach is
    # warned about a request that then stays.
    def self.asking_for_series(coach_profile, series, now:)
      names(coach_profile, SeriesWanted.new(Series::Occurrences.new(series), now), [])
    end

    def self.names(coach_profile, wanted, except)
      bookings = overlapping(Coach::Requests.waiting_bookings(coach_profile).where.not(id: BookingTime.select(:lesson_id)), wanted, except)
      weekly = Coach::Requests.waiting_series(coach_profile).includes(:payer, :series_periods, :series_weeks)
                              .select { !except.include?(_1) && wanted.week_of(Series::Occurrences.new(_1)) }
      moves = wanted.reschedules(Coach::Requests.waiting_reschedules(coach_profile).includes(:reschedule_request_times, lesson: %i[learner payer]))
                    .reject(&:several_times?)
      [ *bookings, *weekly, *moves.map(&:lesson) ].map { _1.payer.name }.uniq
    end

    # A single time taken. A waiting series change competes at its first new time only, as a one-off
    # booking would (decided 6 Dec 2026).
    TimeWanted = Struct.new(:starts_at, :ends_at) do
      def lessons(scope)
        scope.where("starts_at < ? AND ends_at > ?", ends_at, starts_at)
             .select { Overlap.overlaps?(_1.starts_at, _1.ends_at, starts_at, ends_at) }
      end

      def reschedules(scope)
        scope.select { |request| request.times.any? { Overlap.overlaps?(_1.starts_at, _1.ends_at, starts_at, ends_at) } }
      end

      # Whether one time of a request offering several wants this time.
      def wants?(time) = Overlap.overlaps?(time.starts_at, time.ends_at, starts_at, ends_at)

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

      # A waiting series change competes in any week it covers, as it would be once accepted; a
      # change of one lesson at its new time.
      def reschedules(scope)
        scope.select do |request|
          if Coach::SeriesChangeOptions::SCOPES.include?(request.scope)
            Series::Clash.first_shared_week(occurrences, Series::Occurrences.for_change(request), from: now)
          else
            request.times.any? { _1.ends_at > now && Series::Clash.week_at(occurrences, _1.starts_at, _1.ends_at) }
          end
        end
      end

      def week_of(other)
        Series::Clash.first_shared_week(occurrences, other, from: now)
      end

      def wants?(time) = time.ends_at > now && Series::Clash.week_at(occurrences, time.starts_at, time.ends_at).present?
    end

    def self.decline(coach_profile, wanted, except, now)
      CoachLock.with(coach_profile) do
        told = bookings(coach_profile, wanted, except, now) +
               series(coach_profile, wanted, except, now) +
               reschedules(coach_profile, wanted, except, now) +
               lesson_links(coach_profile, wanted, except, now)
        empty_classes(coach_profile, wanted, except, now)
        told.uniq
      end
    end

    # Whoever left one late is freed first, while it is still open.
    def self.empty_classes(coach_profile, wanted, except, now)
      left_classes(coach_profile, wanted)
      (wanted.lessons(GroupClasses::TimeTaken.empty(coach_profile, now: now)) - except).each { GroupClasses::TimeTaken.call(_1) }
    end

    def self.bookings(coach_profile, wanted, except, now)
      waiting = Coach::Requests.waiting_bookings(coach_profile)
      several = waiting.where(id: BookingTime.select(:lesson_id)).includes(:booking_times, :learner, :payer).select do |lesson|
        !except.include?(lesson) && lesson.times.any? { wanted.wants?(_1) } &&
          lesson.times.none? { AcceptBooking.free?(lesson, _1, now: now) }
      end
      (overlapping(waiting.where.not(id: BookingTime.select(:lesson_id)), wanted, except) + several).map do |lesson|
        close(lesson, "declined", now)
        Family.told_of_answer(lesson).each { tell(_1, lesson: lesson, starts_at: lesson.starts_at, ends_at: lesson.ends_at) }
        lesson.payer.name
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
        series.payer.name
      end
    end

    def self.reschedules(coach_profile, wanted, except, now)
      scope = Coach::Requests.waiting_reschedules_all_sides(coach_profile).includes(:reschedule_request_times, lesson: %i[learner payer])
      wanted.reschedules(scope).filter_map do |request|
        next if except.include?(request)
        next if request.several_times? && request.times.any? { Reschedules::Answer.free?(request, _1, request.lesson, now: now) }

        request.update!(status: "declined", answered_at: now)
        coach_proposal = request.requested_by_id == coach_profile.user_id
        # The one who pays; and the other parent as well, when they asked (Family).
        told = coach_proposal ? [ request.lesson.payer ] : Reschedules::Answer.told(request)
        told.each do |user|
          tell(user, lesson: request.lesson, starts_at: request.new_starts_at, ends_at: request.new_ends_at,
                     kind: coach_proposal ? "reschedule_withdrawn" : "time_taken")
        end
        request.lesson.payer.name unless coach_proposal
      end
    end

    # A link closes whole (a series link with all its weeks) and its page then says the time was taken
    # and shows the coach's booking page (spec, 7 Dec 2026). The student is told when someone has claimed
    # it, and the coach is told either way (link_taken).
    def self.lesson_links(coach_profile, wanted, except, now)
      lessons = overlapping(Lesson.where(coach_profile: coach_profile, status: "waiting_for_student"), wanted, except)
      lessons.uniq { _1.recurring_series_id || _1.id }.filter_map do |lesson|
        next unless lesson.reload.status == "waiting_for_student"

        LessonLinks::Close.call(lesson, kind: "another_booking_accepted", now: now, told: lesson.payer)
        times = { starts_at: lesson.starts_at.in_time_zone.iso8601, ends_at: lesson.ends_at.in_time_zone.iso8601 }
        Notify.record(user: coach_profile.user, kind: "link_taken", lesson: lesson, series: lesson.recurring_series,
                      data: times.merge(learner_name: lesson.learner.name))
        next unless lesson.payer

        tell(lesson.payer, lesson: lesson, starts_at: lesson.starts_at, ends_at: lesson.ends_at)
        lesson.payer.name
      end
    end

    def self.left_classes(coach_profile, wanted)
      late = GroupClassPlace.late.includes(:learner, :payer, group_class: { coach_profile: :user })
      empty = GroupClass.where(coach_profile: coach_profile, status: "open", group_class_series_id: nil)
                        .where(id: GroupClassPlace.late.select(:group_class_id))
                        .where.not(id: GroupClassPlace.confirmed.select(:group_class_id))
      GroupClasses::LateCancel.free(late.where(group_class: wanted.lessons(empty)))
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

    private_class_method :names, :decline, :bookings, :series, :reschedules, :lesson_links, :empty_classes, :left_classes, :overlapping, :close, :tell
  end
end
