module Cancellations
  # The cancel sheet's outcome sentences for one lesson: what the payer is charged or gets back,
  # the penalty point, and the calendar line. Wording is approved in the slice 2 plan
  # ("Wording changes" and "Undrawn copy"); the app shows the lines as given.
  class OutcomeLines
    # google: every connected calendar is Google's (CalendarConnection.all_google?), so the line names it.
    def self.for(lesson:, decision:, payment:, coach_connected:, student_connected:, google:)
      new(lesson, decision, payment).lines(coach_connected: coach_connected, student_connected: student_connected, google: google)
    end

    def initialize(lesson, decision, payment)
      @lesson = lesson
      @decision = decision
      @payment = payment
      @payer = payment.payer_first_name
    end

    def lines(coach_connected:, student_connected:, google:)
      [ money_line, coach_line, penalty_line,
        Copy.calendar_line(coach_connected: coach_connected, students: student_connected ? [ @payer ] : [], google: google) ].compact
        .map { Copy.sentences(_1) }
    end

    # What the charge uses: "Priya is charged S$80", "Lisa's 1 h of credit for the lesson is used",
    # "Priya's 1 h of credit for the lesson is used and the card is charged S$40", or, when it comes to S$0,
    # "Priya isn't charged" (the rules may still give credit back, which the caller adds). The card's
    # amount is what a cancellation takes: the distance charge is in it only when the coach still
    # charges it with no trip (Lessons::Payment#no_trip_card_cents).
    def charge_clause
      credits = "#{@payer}'s #{Copy.credits(@payment.credit_minutes)} for the lesson is used" if @payment.credit_minutes.positive?
      card = Copy.money(@payment.no_trip_card_cents) if @payment.no_trip_card_cents.positive?
      if credits && card then "#{credits} and #{@payment.no_card? ? owes(card) : "the card is charged #{card}"}"
      elsif credits then credits
      elsif card then @payment.no_card? ? owes(card) : "#{@payer} is charged #{card}"
      else "#{@payer} isn't charged"
      end
    end

    private

    def owes(card) = "#{@payer} owes #{card} (no card saved)"

    def money_line
      return not_charged_line unless @decision.charged

      case @decision.reason
      when "weather" then weather_line
      when "student"
        # Charged only inside the window; before it the cancellation is free (not_charged_line).
        if waivable?
          "#{charge_clause}: the lesson is inside your #{@lesson.cancellation_window_name}. "             "You can waive some or all of it #{@payment.no_card? && @payment.no_trip_card_cents.positive? ? 'once it is paid' : 'afterwards'}."
        else
          "#{charge_clause}."
        end
      else
        "#{charge_clause}."
      end
    end

    # A weather cancellation spends what was reserved, so the coach is paid, and gives the lesson's
    # length back as new credit. The line says only what reaches the payer (Joshua, 11 Dec 2026):
    # "Lisa gets 1 h of credit back for this weather cancellation.", with any card charge first.
    def weather_line
      credit = Copy.credits(@decision.credit_back_minutes)
      card = @payment.no_trip_card_cents
      if card.zero? then "#{@payer} gets #{credit} back for this weather cancellation#{Credits::AfterPayment.once_paid(@lesson, now: Time.current)}."
      elsif @payment.no_card? then "#{owes(Copy.money(card))} and gets #{credit} for this weather cancellation once it is paid."
      elsif @payment.credit_minutes.zero? then "#{@payer} is charged #{Copy.money(card)} and gets #{credit} for this weather cancellation."
      else "#{@payer}'s card is charged #{Copy.money(card)}, and #{@payer} gets #{credit} for this weather cancellation."
      end
    end

    # What the coach gets for a lesson the weather cancels, and that the hour given back brings nothing more (D120):
    # "You earn S$76.12 for this lesson. The hour Wei gets back pays you nothing later." Credit from a purchase pays the
    # coach as this lesson uses it (Packages::Earn), what is left of its cents included, so it is said without a figure;
    # any other credit (a package paid upfront, or given back for an earlier lesson) has no money still to come.
    def coach_line
      return unless @decision.charged && @decision.reason == "weather" && Payments.on? && !@lesson.paid_in_old_app

      minutes = @decision.credit_back_minutes
      "#{coach_earns} The #{minutes == 60 ? 'hour' : Copy.duration(minutes)} #{@payer} gets back pays you nothing later."
    end

    def coach_earns
      cents = @lesson.fee.coach_receives_cents(@payment.no_trip_card_cents) + @payment.hicoach_pays_cents(no_trip: true)
      money = "#{Copy.money(cents)} for this lesson#{' once it is paid' if @payment.no_card? && @payment.no_trip_card_cents.positive?}" if cents.positive?
      worth = CreditUse.where(lesson: @lesson).where.not(status: "returned").joins(credit_batch: :package_purchase).exists?(package_purchases: { payout: "per_lesson" })
      if money && worth then "You earn #{money}, and what the credit used for it is worth."
      elsif worth then "You earn what the credit used for this lesson is worth."
      elsif @payment.credit_minutes.zero? then "You earn #{money || Copy.money(0)}."
      else [ ("You earn #{money}." if money), "The credit used for #{money ? 'it' : 'this lesson'} adds nothing more to your wallet." ].compact.join(" ")
      end
    end

    # Whether a waiver could still give something back (Waivers.max_minutes, as Waivable uses).
    def waivable?
      Waivers.max_minutes(lesson_minutes: @lesson.duration_minutes, credit_back_minutes: @decision.credit_back_minutes).positive?
    end

    # "Priya isn't charged." then what happens to the card and to the reserved credits.
    def not_charged_line
      return Copy.old_app_money_back_to(@payer) if @lesson.paid_in_old_app

      parts = [ "#{@payer} isn't charged." ]
      if (taken = Payments::TakenEarly.back_clause(@lesson, now: Time.current)) then parts = [ "#{taken.upcase_first} for #{@payer}." ]
      elsif @payment.card_cents.positive?
        parts << (@payment.hold_placed? ? "The #{Copy.money(@payment.held_cents)} hold on the card is released." : "Nothing is taken from the card.")
      end
      parts += Credits.back_clauses(@payment.back_minutes, @payment.expired_minutes, @payer, kept_until: Credits.kept_until_for(@decision.reason, Time.current))
                      .map { "#{_1.upcase_first}." }
      parts.join(" ")
    end

    # Weather gives no penalty point and says nothing about it (Joshua, 11 Dec 2026).
    def penalty_line
      "You get 1 penalty point, because the lesson is less than 24 hours away." if @decision.penalty_reason
    end
  end
end
