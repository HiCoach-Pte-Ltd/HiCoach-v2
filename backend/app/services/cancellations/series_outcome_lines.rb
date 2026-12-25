module Cancellations
  # The cancel sheet's outcome sentences for "This and all future lessons" of a series: the lessons
  # cancelled, what the payer is charged or gets back summed over them, the penalty points and the
  # calendar line. Same rules and sentence shapes as OutcomeLines (one lesson); the summed wording is
  # the slice 2 plan's ("3 lessons are cancelled. Lisa isn't charged; 3 h of credit goes back to Lisa's
  # credits." / "You get 1 penalty point, for the lesson less than 24 hours away."), the rest follows it.
  class SeriesOutcomeLines
    # cancellations: [[Lesson, Rules::Decision, Lessons::Payment]], one per lesson, earliest first,
    # all for the same reason and payer.
    # google: every connected calendar is Google's (CalendarConnection.all_google?), so the line names it.
    def self.for(cancellations, coach_connected:, student_connected:, google:)
      new(cancellations).lines(coach_connected: coach_connected, student_connected: student_connected, google: google)
    end

    def initialize(cancellations)
      @all = cancellations
      @payer = cancellations.first[2].payer_first_name
      @reason = cancellations.first[1].reason
    end

    def lines(coach_connected:, student_connected:, google:)
      student = (@payer if student_connected)
      calendar = if @all.size == 1
        Copy.calendar_line(coach_connected: coach_connected, students: [ student ].compact, google: google)
      else
        Copy.lessons_calendar_line(coach_connected: coach_connected, student: student, google: google)
      end
      [ "#{count_sentence} #{money_sentence}", penalty_line, calendar ].compact.map { Copy.sentences(_1) }
    end

    private

    def count_sentence
      @all.size == 1 ? "1 lesson is cancelled." : "#{@all.size} lessons are cancelled."
    end

    def noun(group) = group.size == 1 ? "the lesson" : "the lessons"
    def decisions(group) = group.map { _1[1] }
    def payments(group) = group.map { _1[2] }
    def credit_back(group) = decisions(group).sum(&:credit_back_minutes)

    def money_sentence
      charged = @all.select { _1[1].charged }
      return not_charged_sentence(@all) if charged.empty?

      case @reason
      when "weather" then with_credit_back(@all, "#{Copy.credits(credit_back(@all))} for booked or new lessons with you")
      when "student" then student_asked_sentence(charged, @all - charged)
      else "#{charge_clause(@all)}."
      end
    end

    # Lessons inside the window are charged and can be waived; the ones before it are cancelled free.
    def student_asked_sentence(inside, before)
      window = "inside your #{inside.first[0].cancellation_window_name}."
      if before.empty?
        "#{charge_clause(inside)}: #{noun(inside)} #{inside.size == 1 ? 'is' : 'are'} #{window} You can waive some or all of it afterwards."
      else
        dates = inside.map { Copy.day(_1[0].starts_at) }.to_sentence
        others = before.size == 1 ? "The other lesson isn't charged" : "The other #{before.size} lessons aren't charged"
        "#{charge_clause(inside)}: the #{dates} #{inside.size == 1 ? 'lesson is' : 'lessons are'} #{window} " \
          "You can waive some or all of #{inside.size == 1 ? 'that lesson' : 'those lessons'} afterwards. " \
          "#{not_charged_sentence(before, others)}"
      end
    end

    # "Priya is charged S$240", "Lisa's 3 h of credit for the lessons is used", both joined with "and
    # the card is charged", or "Priya isn't charged" when it comes to S$0.
    def charge_clause(group)
      credit_minutes = payments(group).sum(&:credit_minutes)
      card_cents = payments(group).sum(&:no_trip_card_cents)
      credits = "#{@payer}'s #{Copy.credits(credit_minutes)} for #{noun(group)} is used" if credit_minutes.positive?
      card = Copy.money(card_cents) if card_cents.positive?
      owes = "#{@payer} owes #{card} (no card saved)" if card && payments(group).all? { _1.no_trip_card_cents.zero? || _1.no_card? }
      if credits && card then "#{credits} and #{owes || "the card is charged #{card}"}"
      elsif credits then credits
      elsif card then owes || "#{@payer} is charged #{card}"
      else "#{@payer} isn't charged"
      end
    end

    def with_credit_back(group, gets)
      credit_minutes = payments(group).sum(&:credit_minutes)
      card_cents = payments(group).sum(&:no_trip_card_cents)
      if credit_minutes.zero? then "#{charge_clause(group)} and gets #{gets}."
      elsif card_cents.zero? then "#{charge_clause(group)}, and #{@payer} gets #{gets}."
      else "#{charge_clause(group)}. #{@payer} gets #{gets}."
      end
    end

    # "Lisa isn't charged; the S$80 hold on the card is released and 3 h of credit goes back to Lisa's
    # credits." Lessons not held yet need no words beside a released hold.
    # Those the old app was paid for come first, by their days: HiCoach gives that money back.
    def not_charged_sentence(group, subject = "#{@payer} isn't charged")
      old, group = group.partition { _1[0].paid_in_old_app }
      return [ Copy.old_app_money_back_for(@payer, old.map(&:first)), (not_charged_sentence(group, Copy.others_not_charged(@payer, group.size)) if group.any?) ].compact.join(" ") if old.any?

      taken = group.filter_map { Payments::TakenEarly.back_clause(_1[0], now: Time.current) }
      held = payments(group).reject { Payments::TakenEarly.payment(_1.lesson) }.select(&:hold_placed?).sum(&:held_cents)
      card = payments(group).sum(&:card_cents)
      parts = []
      if held.positive? then parts << "the #{Copy.money(held)} hold on the card is released"
      elsif card.positive? && taken.empty? then parts << "nothing is taken from the card"
      end
      parts += taken
      parts += Credits.back_clauses(payments(group).sum(&:back_minutes), payments(group).sum(&:expired_minutes), @payer,
                                    kept_until: Credits.kept_until_for(@reason, Time.current))
      parts.empty? ? "#{subject}." : "#{subject}; #{parts.to_sentence}."
    end

    def penalty_line
      points = decisions(@all).count(&:penalty_reason)
      if points == 1
        "You get 1 penalty point, for the lesson less than 24 hours away."
      elsif points > 1
        "You get #{points} penalty points, for the #{points} lessons less than 24 hours away."
      elsif @reason == "weather" && decisions(@all).any?(&:within_24_hours)
        "No penalty point: weather cancellations don't count."
      end
    end
  end
end
