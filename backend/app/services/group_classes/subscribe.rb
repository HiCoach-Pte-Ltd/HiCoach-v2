module GroupClasses
  # Students join a weekly class paying monthly, or change to it from paying for each class (spec,
  # "Monthly subscriptions", Joshua, 11 Dec 2026). What is left of this month is paid now; with no
  # class left in it, nothing is, and the first payment is on the 1st. Join has checked that they can
  # join and that there is space.
  class Subscribe
    def initialize(group_class, user, now:)
      @class = group_class
      @series = group_class.group_class_series
      @user = user
      @now = now
    end

    # A Join::Result: joined, or needs_approval with the month the bank wants to approve. Raises
    # Requests::Refused (card_declined, card_not_singapore, class_full, class_closed, card_hold_unavailable);
    # anyone paid for before that has joined.
    def call(learners)
      months = CoachLock.with(@class.coach_profile) { learners.filter_map { start(_1) } }
      waiting = months.select { pay(_1).open? }.first
      return Join::Result.new(status: :needs_approval, month: waiting) if waiting

      Join::Result.new(status: :joined, learners: learners)
    rescue Payments::Unavailable
      let_go(months)
      refuse("card_hold_unavailable")
    rescue Requests::Refused
      let_go(months)
      raise
    end

    # Someone this login pays for in the class already changes to paying monthly, from the next class.
    # Refused: coach_off, class_no_place, class_not_monthly, class_started, payment_owed, card_needed, and as call.
    def switch(learner_id)
      refuse("coach_off") unless Identity::Access.bookable?(@class.coach_profile)
      refuse("class_not_monthly") unless @series&.monthly_price_cents
      refuse("class_started") unless @class.to_come?(@now)
      member = @series.members.confirmed.where(pays_monthly: false, payer: @user).find_by(learner_id: learner_id.to_s)
      refuse("class_no_place") unless member && Monthly.places_for(@series, member.learner, @now).any?
      refuse("payment_owed", "class_payment_owed") if Payments.on? && UnpaidCharge.owing_by?(@user)
      refuse("card_needed", "class_card_needed") if Payments.on? && !@user.usable_card(@now.in_time_zone.to_date)

      call([ member.learner ])
    end

    private

    # The month to pay, or nil when there is nothing to pay now and they have joined.
    def start(learner)
      month = PayMonth.open(@series, learner: learner, payer: @user, joining: true, now: @now) if Payments.on?
      PayMonth.give(@series, learner, @user, now: @now) if month.nil?
      month
    end

    def pay(month)
      PayMonth.new(month, now: @now).call
      return month unless month.status == "failed"

      code = month.failure_code
      refuse(code) if PayMonth::GONE.include?(code) || code == PayMonth::NOT_SINGAPORE
      refuse("card_declined", "class_month_declined")
    end

    # Those not paid for yet don't join. One waiting for its bank is left out too: they start again.
    def let_go(months)
      CoachLock.with(@class.coach_profile) { Array(months).each { PayMonth.fail!(_1, "let_go") if _1.reload.open? } }
    end

    def refuse(code, sentence = code)
      raise Requests::Refused.new(code, Copy.refusal(sentence))
    end
  end
end
