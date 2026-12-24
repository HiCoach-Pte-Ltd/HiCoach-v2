module Requests
  # The answer deadline timer (spec, "Booking a lesson" and "Rescheduling"): whatever is still waiting
  # for an answer at its deadline (answer_by) lapses, for every coach.
  #   a waiting booking           cancelled, with a Cancellation no_answer_from_coach (free: the hold is
  #                               released or the reserved credit goes back; no penalty point); the payer
  #                               is told (Notify request_expired) with the time they wanted, from which
  #                               the student side shows the coach's other open times
  #   a waiting series request    cancelled at its first lesson's deadline, with any lesson waiting as part
  #                               of it (cancelled the same way as a booking); the payer is told once
  #   a waiting reschedule request lapsed (either side's; nobody answered it); the lesson stays as booked,
  #                               and the side that asked is told so (Notify reschedule_lapsed) with the
  #                               time they asked for (spec, 7 Dec 2026)
  # A request offering several times lapses when the last of them can no longer be picked
  # (RescheduleRequest#answer_by); it is looked at from its earliest time's deadline on.
  # A request lapses at its deadline exactly, the moment an answer is refused as too late. Each one
  # lapses in its own CoachLock and is checked again once locked, so a request answered at the same
  # moment is never lapsed. One that fails is reported and rolled back; the others still lapse.
  class Lapse
    # How far before its start a request's deadline can be (Lesson.answer_by_for): only requests for
    # times up to this far ahead can be due.
    LEAD = 1.hour

    def initialize(now:)
      @now = now
    end

    # Returns what lapsed: { lessons: [Lesson], series: [RecurringSeries], reschedules: [RescheduleRequest] }.
    # lessons are the bookings that lapsed on their own, not the lessons of a lapsed series request.
    def call
      # Series first: once a series request is cancelled, its waiting lessons would read as bookings.
      series = each_due(due_series) { lapse_series(_1) }
      lessons = each_due(due_bookings) { lapse_booking(_1) }
      reschedules = each_due(due_reschedules) { lapse_reschedule(_1) }
      { lessons: lessons, series: series, reschedules: reschedules }
    end

    private

    def due_bookings
      Lesson.waiting_for_coach.where("starts_at <= ?", @now + LEAD).order(:starts_at, :id)
    end

    def due_series
      # The first lesson is on or after starts_on; the exact deadline is checked per series, once locked.
      RecurringSeries.where(status: "waiting_for_coach").where("starts_on <= ?", (@now + LEAD).in_time_zone.to_date)
                     .order(:starts_on, :id)
    end

    def due_reschedules
      RescheduleRequest.where(status: "waiting").joins(:lesson)
                       .where("reschedule_requests.new_starts_at <= ? OR lessons.starts_at <= ?", @now + LEAD, @now)
                       .order(:created_at, :id)
    end

    # Lapses each record in its own lock and transaction; returns the ones that lapsed.
    def each_due(records)
      records.filter_map do |record|
        yield(record)
      rescue StandardError => e
        Rails.error.report(e, context: { lapse: record.class.name, id: record.id })
        nil
      end
    end

    def lapse_booking(lesson)
      CoachLock.with(lesson.coach_profile) do
        lesson.reload
        next unless Coach::Requests.waiting_bookings(lesson.coach_profile).exists?(id: lesson.id) && due?(lesson.answer_by)

        cancel(lesson)
        Family.told_of_answer(lesson).each { tell(_1, lesson: lesson, starts_at: lesson.starts_at, ends_at: lesson.ends_at) }
        lesson
      end
    end

    def lapse_series(series)
      CoachLock.with(series.coach_profile) do
        series.reload
        next unless Coach::Requests.waiting_series(series.coach_profile).exists?(id: series.id) && due?(series.answer_by)

        series.update!(status: "cancelled")
        series.lessons.waiting_for_coach.each { cancel(_1) }
        starts_at = series.first_starts_at
        tell(series.payer, series: series, starts_at: starts_at, ends_at: starts_at + series.duration_minutes.minutes)
        series
      end
    end

    def lapse_reschedule(request)
      coach = request.lesson.coach_profile
      CoachLock.with(coach) do
        request.reload
        next unless Coach::Requests.waiting_reschedules_all_sides(coach).exists?(id: request.id) && due?(request.answer_by)

        request.update!(status: "lapsed")
        lesson = request.lesson
        data = { starts_at: request.new_starts_at.in_time_zone.iso8601, ends_at: request.new_ends_at.in_time_zone.iso8601,
                 lesson_starts_at: lesson.starts_at.in_time_zone.iso8601, scope: request.scope,
                 times: (request.times.map { { starts_at: _1.starts_at.in_time_zone.iso8601, ends_at: _1.ends_at.in_time_zone.iso8601 } } if request.several_times?) }.compact
        # Whoever asked; and the parent who pays, when the other parent asked (Family).
        ::Reschedules::Answer.told(request).each do |user|
          Notify.record(user: user, kind: "reschedule_lapsed", lesson: lesson, series: lesson.recurring_series, data: data)
        end
        request
      end
    end

    # A request is due at its deadline exactly: answering is refused from then on (Answering.refuse_if_late!).
    def due?(answer_by)
      @now >= answer_by
    end

    def cancel(lesson)
      decision = Cancellations::Rules.decide(lesson: lesson, kind: "no_answer_from_coach", now: @now)
      Cancellation.create!(lesson: lesson, reason: decision.reason, inside_window: decision.inside_window, cancelled_at: @now)
      lesson.update!(status: "cancelled")
    end

    def tell(payer, starts_at:, ends_at:, lesson: nil, series: nil)
      Notify.record(user: payer, kind: "request_expired", lesson: lesson, series: series,
                    data: { starts_at: starts_at.in_time_zone.iso8601, ends_at: ends_at.in_time_zone.iso8601 })
    end
  end
end
