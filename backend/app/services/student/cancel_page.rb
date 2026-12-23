module Student
  # The page that asks before a student cancels, hicoach.app/home/lessons/<id>/cancel (spec,
  # "Student side, 8 Dec 2026", and the wording of the plan review, 7 Dec 2026): what cancelling
  # costs, for this lesson or for this and all future lessons. Every sentence is written here; the
  # view shows it as given.
  class CancelPage
    Line = Data.define(:when_line, :cost_line, :charged)

    attr_reader :lesson, :scope

    # scope: this_lesson or all_later; nil while a lesson of a weekly series hasn't picked one.
    # user: who is asking. When the other parent pays for the lesson (Family), the cost is theirs:
    # "Lisa pays S$80".
    def initialize(lesson, scope:, now:, user: nil)
      @lesson = lesson
      @payer_name = Copy.first_name(Family.payer_for(user, lesson)&.name) if user
      @scope = scope.presence
      @scope = "this_lesson" if @scope.nil? && !series?
      @now = now
    end

    def coach_first_name = Copy.first_name(@lesson.coach_profile.user.name)
    def lesson_path = "/home/lessons/#{@lesson.id}"
    def cancel_path = "#{lesson_path}/cancel"

    def series? = Lessons::CancelByStudent.series?(@lesson)

    # A lesson of a weekly series first picks what to cancel.
    def ask_scope? = @scope.nil?

    def scope_question = "Do you want to cancel just this lesson, or this and all future lessons?"

    # [scope, label] for the two buttons.
    def scope_choices
      [ [ "this_lesson", "Just this lesson" ], [ "all_later", "This and all future lessons" ] ]
    end

    def all_later? = @scope == "all_later"

    # "Cancel Sat 19 Dec, 11:00 am?" or "Cancel every lesson from Sat 19 Dec?"
    def question
      all_later? ? "Cancel every lesson from #{Copy.day(@lesson.starts_at)}?" : "Cancel #{Copy.day_time(@lesson.starts_at)}?"
    end

    # The sentences under the question.
    def intro_lines
      return [ cost_line(@lesson), free_until_line ].compact unless all_later?

      [ "Your #{weekly_time} lessons with #{coach_first_name} stop, and #{coach_first_name} can give the time to someone else." ]
    end

    # For this and all future lessons: each lesson with what it costs.
    def lines
      return [] unless all_later?

      lessons.map { Line.new(when_line: Copy.day_time(_1.starts_at), cost_line: cost_line(_1), charged: charged?(_1)) }
    end

    # What this page says it costs, in all: sent back on cancelling (Lessons::CancelByStudent).
    def shown_cost = Lessons::CancelByStudent.cost(lessons, now: @now)

    # The same, said to the one who pays once someone else has cancelled this lesson late (Lessons::CancelByStudent).
    # Asked before it is cancelled.
    def told_line = "It was #{late_words(@lesson)}, so #{pay_clause(@lesson)}."

    def note_label = "Tell #{coach_first_name} why (optional)"
    def note_max = Lessons::CancelByStudent::NOTE_MAX_LENGTH

    def button = all_later? && lessons.size > 1 ? "Cancel these #{lessons.size} lessons" : "Cancel lesson"
    def keep_label = all_later? ? "Keep the lessons" : "Keep the lesson"

    # What the lesson's page says once it is done. scope: what was cancelled, this_lesson or all_later.
    def self.done_notice(lessons, coach_first_name, scope:, user:, now:)
      done = lessons.size == 1 ? "The lesson is cancelled" : "#{lessons.size} lessons are cancelled"
      [ "#{done}#{', and the weekly lesson has stopped' if scope == 'all_later'}. #{coach_first_name} has been told.",
        credit_moved_line(lessons, user, now: now) ].compact.join(" ")
    end

    # "1 h of the credit that came back now pays for your coming lessons, in place of your card.": it went to lessons
    # already booked (Credits::TopUp), so there is less to book with than the lesson says was left. Nil when none did,
    # and for the parent who doesn't pay. What was left is kept with the last lesson whose credit moved, before any went.
    def self.credit_moved_line(lessons, user, now:)
      lesson = lessons.reverse.find { _1.reload.credit_left_minutes } or return
      left = lesson.credit_left_minutes
      return if lesson.payer_id != user.id

      whose = { payer_id: lesson.payer_id, coach_profile_id: lesson.coach_profile_id, sport_id: lesson.sport_id }
      moved = left - Credits.balance(**whose, now: now).minutes
      "#{Copy.duration(moved)} of the credit that came back now pays for your coming lessons, in place of your card." if moved.positive?
    end
    private_class_method :credit_moved_line

    private

    def lessons
      @lessons ||= Lessons::CancelByStudent.lessons_for(@lesson, scope: @scope, now: @now)
    end

    def decision(lesson)
      Cancellations::Rules.decide(lesson: lesson, kind: Lessons::CancelByStudent::KIND, now: @now)
    end

    def charged?(lesson) = decision(lesson).charged

    # "Nothing is charged." with what happens to the lesson's credit, or "It's less than 24 hours before the lesson,
    # so you pay S$80 and get no credit."
    def cost_line(lesson)
      return free_line(lesson, Credits.freed_by_cancelling(lesson, now: @now)) unless charged?(lesson)

      "It's #{late_words(lesson)}, so #{pay_clause(lesson)}."
    end

    # "Nothing is charged. Your 1 h of credit comes back, and still expires on 31 Dec." Credit past its last day can't
    # be booked with again (spec, "Buying a package"). The other parent reads whose credit it is and no dates.
    # Money taken early (Payments::TakenEarly) comes back as credit too.
    def free_line(lesson, freed)
      back, expired = freed.back, freed.expired_minutes
      whose = @payer_name ? "#{@payer_name}'s" : "your"
      why = @payer_name ? "it has expired" : "it expired on #{Credits.expiry_day(freed.expired_on, @now)}" if expired.positive?
      taken = Payments::TakenEarly.back_clause(lesson, now: @now)
      if expired.positive? && back.none?
        return "#{taken&.upcase_first || 'Nothing is charged'}, but #{whose} #{Copy.credits(expired)} for the lesson doesn't come back: #{why}."
      end

      [ taken ? "#{taken.upcase_first}." : "Nothing is charged.", ("#{whose.upcase_first} #{Copy.credits(back.minutes)} comes back#{expiry_clause(back)}." unless back.none?),
        ("The other #{Copy.duration(expired)} doesn't come back: #{why}." if expired.positive?) ].compact.join(" ")
    end

    # ", and still expires on 31 Dec"; ", and 15 min of it still expires on 31 Dec" when the rest lasts longer.
    def expiry_clause(back)
      return if @payer_name || back.expires_on.nil?

      part = "#{Copy.duration(back.expiring_minutes)} of it " if back.expiring_minutes < back.minutes
      ", and #{part}still expires on #{Credits.expiry_day(back.expires_on, @now)}"
    end

    def late_words(lesson)
      if lesson.cancellation_night_before_minute
        "after #{CancellationWindow.clock(lesson.cancellation_night_before_minute)} the night before the lesson"
      else
        hours = lesson.cancellation_window_hours
        "less than #{hours} #{'hour'.pluralize(hours)} before the lesson"
      end
    end

    # What a late cancellation takes: the card, the credit reserved for the lesson, both, or nothing (a promo code paid).
    def pay_clause(lesson)
      payment = Lessons::Payment.new(lesson, now: @now)
      credit = Copy.credits(payment.credit_minutes) if payment.credit_minutes.positive?
      card = Copy.money(payment.no_trip_card_cents) if payment.no_trip_card_cents.positive?
      taken = Payments::TakenEarly.waiting(lesson)
      return "#{"#{@payer_name ? "#{@payer_name}'s" : 'your'} #{credit} for the lesson is used, and " if credit}the " \
             "#{Copy.money(taken.charged_cents)} already taken from the card pays for it and doesn't come back" if taken
      return other_pays_clause(credit, card) if @payer_name

      if credit && card then "your #{credit} for the lesson is used and you pay #{card}"
      elsif credit then "your #{credit} for the lesson is used and doesn't come back"
      else "you pay #{card || "nothing"} and get no credit"
      end
    end

    # The same, when the other parent pays for the lesson.
    def other_pays_clause(credit, card)
      if credit && card then "#{@payer_name}'s #{credit} for the lesson is used and #{@payer_name} pays #{card}"
      elsif credit then "#{@payer_name}'s #{credit} for the lesson is used and doesn't come back"
      else "#{@payer_name} pays #{card || "nothing"} and gets no credit"
      end
    end

    # Only for a lesson that is still free to cancel.
    def free_until_line
      return if charged?(@lesson) || Cancellations::Rules.free?(@lesson)

      "Free to cancel until #{Copy.day_time(@lesson.free_to_cancel_until)}."
    end

    # "Saturday 11:00 am": where this week sits in the weekly pattern, which a change can have moved.
    def weekly_time
      pattern = Coach::RescheduleLines.pattern_start(@lesson)
      "#{pattern.strftime('%A')} #{Copy.time(pattern)}"
    end
  end
end
