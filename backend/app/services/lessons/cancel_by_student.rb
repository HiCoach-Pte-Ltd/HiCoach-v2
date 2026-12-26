module Lessons
  # The student, or the parent who pays, cancels a booked lesson on their own pages (spec,
  # "Cancellations: Student cancels", "Recurring lessons" and "Student side, 8 Dec 2026"): this
  # lesson only, or, for a lesson of a weekly series, this and all future lessons, which ends the
  # series.
  #
  # Each lesson cancelled gets a Cancellation with the decision of Cancellations::Rules (kind
  # student): free before the coach's cancellation window closes, charged in full inside it. That
  # holds for every lesson of an ended series too, each by its own window ("Series cancellations and
  # holidays"). The card is charged from its hold, or the hold released, by the checks that already
  # do so for any cancellation (CardChargesJob, CardHoldsJob). Waiting reschedule requests on a
  # cancelled lesson lapse. No penalty point: the coach did nothing.
  #
  # The coach is told once (lesson_cancelled_by_student), with every lesson cancelled, which of them
  # are charged, and the student's note if they typed one. A student who ends a series is told too
  # (series_cancelled_by_student).
  #
  # The page and the app send back what they said it costs (shown_cost). When that has changed since, because the
  # free time ran out while the page was open, nothing is cancelled and the page says what it costs now. The same for
  # a lesson that was moved since, or another list of lessons than the page had: it asked to cancel other days.
  #
  # Sent again by the same person (a double tap, or a lost answer), it answers as the first time and changes nothing.
  #
  # Refused (Requests::Refused): invalid_scope (all_later on a lesson with no active series),
  # not_cancellable (not booked, or started), cancel_cost_changed, reason_needed (a note over 300 characters).
  class CancelByStudent
    KIND = "student".freeze
    SCOPES = CancelByCoach::SCOPES
    NOTE_MAX_LENGTH = CancelByCoach::NOTE_MAX_LENGTH

    # Whether the payer can cancel this lesson now: booked, and not started.
    def self.cancellable?(lesson, now:)
      lesson.status == "confirmed" && lesson.starts_at > now
    end

    # Whether "this and all future lessons" is offered: the lesson belongs to a running series.
    def self.series?(lesson)
      lesson.recurring_series&.status == "active"
    end

    # Checks the scope and that the lesson can be cancelled now; refuses otherwise. A lesson cancelled already says so
    # whatever the scope: its weekly lesson may have stopped with it.
    def self.check!(lesson, scope:, now:)
      unless SCOPES.include?(scope) && (scope == "this_lesson" || lesson.status == "cancelled" || series?(lesson))
        raise ::Requests::Refused.new("invalid_scope", Copy.refusal("cancel_scope"))
      end
      return if cancellable?(lesson, now: now)

      raise ::Requests::Refused.new("not_cancellable", Copy.lesson_refusal("not_cancellable", lesson))
    end

    # The lessons a cancellation covers, in order (as the coach's: CancelByCoach.lessons_for).
    def self.lessons_for(lesson, scope:, now:)
      CancelByCoach.lessons_for(lesson, scope: scope, now: now)
    end

    # What cancelling these lessons now costs, to compare and never to show: how many are charged, and the minutes
    # of credit and the cents they take. Credit past its last day doesn't come back from a free one, so it counts.
    # Then the credit that comes back, with money taken early that becomes credit, and when each of them is: a page
    # from before 26 Dec 2026 sends neither (refuse_other!).
    def self.cost(lessons, now:)
      charged, free = lessons.partition { Cancellations::Rules.decide(lesson: _1, kind: KIND, now: now).charged }
      payments = charged.map { Payment.new(_1, now: now) }
      freed = free.map { Credits.freed_by_cancelling(_1, now: now) }
      credit_minutes = payments.sum(&:credit_minutes) + freed.sum(&:expired_minutes)
      [ charged.size, credit_minutes, payments.sum(&:no_trip_card_cents),
        "#{freed.sum { _1.back.minutes }}#{Payments::TakenEarly.mark(free)}", *lessons.map { _1.starts_at.to_i } ].join("-")
    end

    # user: the login that pays for the lesson, or another parent of the child it is for (Family).
    # A late cancellation is charged to the one who pays, whoever cancels; they are told
    # (lesson_changed_by_parent). shown_cost: Student::CancelPage#shown_cost as the page was drawn; nil from an app
    # build that doesn't send it, and then nothing is compared.
    def initialize(user, lesson, scope:, now:, note: nil, shown_cost: nil)
      @user = user
      @lesson = lesson
      @scope = scope.to_s.presence || "this_lesson"
      @note = note.to_s.squish.presence
      @shown_cost = shown_cost.to_s.presence
      @now = now
    end

    # The lessons cancelled.
    def call
      CoachLock.with(@lesson.coach_profile) do
        Family.member!(@user, @lesson.reload)
        done = cancelled_already
        next done if done

        self.class.check!(@lesson, scope: @scope, now: @now)
        if @note && @note.length > NOTE_MAX_LENGTH
          raise ::Requests::Refused.new("reason_needed", Copy.refusal("reason_too_long"))
        end
        BlockedWords.check!(@note, code: "reason_needed")

        lessons = self.class.lessons_for(@lesson, scope: @scope, now: @now)
        refuse_other!(self.class.cost(lessons, now: @now)) if @shown_cost

        cost_line = cost_line(lessons)
        decisions = lessons.map { cancel(_1) }
        CancelByCoach.end_series!(@lesson, now: @now) if @scope == "all_later"
        notify(lessons, decisions, cost_line)
        lessons
      end
    end

    private

    def refuse_other!(now)
      sent, now = [ @shown_cost, now ].map { _1.split("-") }
      now = now.first(3) if sent.size == 3
      return if sent == now

      message = if sent[4] != now[4] then Copy.moved_since(@lesson.starts_at)
      elsif sent.drop(5) != now.drop(5) then Copy.refusal("cancel_lessons_changed")
      else Copy.refusal("cancel_cost_changed")
      end
      raise ::Requests::Refused.new("cancel_cost_changed", message)
    end

    # What the same person's same cancellation cancelled before, or nil.
    def cancelled_already
      cancellation = @lesson.cancellation
      return unless cancellation&.reason == KIND && cancellation.cancelled_by_id == @user.id
      return [ @lesson ] if @scope == "this_lesson"
      return unless @lesson.recurring_series&.status == "cancelled"

      @lesson.recurring_series.lessons.joins(:cancellation).order(:starts_at)
             .where(cancellations: { cancelled_at: cancellation.cancelled_at, cancelled_by_id: @user.id }).to_a
    end

    def cancel(lesson)
      decision = Cancellations::Rules.decide(lesson: lesson, kind: KIND, now: @now)
      Cancellation.create!(lesson: lesson, reason: decision.reason, inside_window: decision.inside_window,
                           cancelled_at: @now, cancelled_by: @user, note: @note)
      lesson.update!(status: "cancelled")
      Reschedules::LapseWaiting.for_lesson(lesson, now: @now)
      decision
    end

    # What it costs the one who pays, in the cancel page's words, for telling them when someone else cancels: what the
    # late lesson takes, or that nothing is charged. nil with two lessons late at once: they keep the general sentence.
    def cost_line(lessons)
      return if @lesson.payer.nil? || @lesson.payer_id == @user.id

      late = lessons.select { Cancellations::Rules.decide(lesson: _1, kind: KIND, now: @now).charged }
      page = ->(lesson, scope = "this_lesson") { ::Student::CancelPage.new(lesson, scope: scope, now: @now, user: @lesson.payer) }
      return page.(late.first || lessons.first).told_line if late.one? || lessons.one?

      page.(@lesson, @scope).told_free_line if late.empty?
    end

    def notify(lessons, decisions, cost_line)
      data = { starts_at: iso(@lesson.starts_at), ends_at: iso(@lesson.ends_at), scope: @scope,
               lessons: lessons.zip(decisions).map { |lesson, decision|
                 { starts_at: iso(lesson.starts_at), ends_at: iso(lesson.ends_at), charged: decision.charged,
                   free_code: (Payment.new(lesson, now: @now).late_free_code if decision.charged) }.compact
               } }
      data[:note] = @note if @note
      series = @lesson.recurring_series
      Notify.record(user: @lesson.coach_profile.user, kind: "lesson_cancelled_by_student", lesson: @lesson, series: series, data: data)
      Family.tell_payer(@lesson, by: @user, change: "cancelled", data: data.except(:note).merge({ cost_line: cost_line }.compact))
      OtherParents.tell_of("cancelled", @lesson, by: @user, weekly: @scope == "all_later" || nil)
      return unless @scope == "all_later"

      Notify.record(user: @user, kind: "series_cancelled_by_student", lesson: @lesson, series: series, data: data.except(:note))
    end

    def iso(time) = time.in_time_zone.iso8601
  end
end
