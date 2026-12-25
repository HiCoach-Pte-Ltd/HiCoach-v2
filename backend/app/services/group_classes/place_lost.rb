module GroupClasses
  # A student's place in a class whose payment can't be held is given up (spec, "Paying per class,
  # the hold"): the card was declined, or there was still no hold at its deadline
  # (Payments::ClassHold.deadline). Only that student loses their place: the class and everyone else
  # in it carry on. Nothing is charged.
  #
  # In a weekly class it is that week's place only, and the student keeps the later weeks; the third
  # time, they leave the weekly class, as a weekly lesson stops after 3 (Payments::HoldFailed). Only the
  # weeks of the parent who pays for the weekly class count: a week the other parent added is their own.
  #
  # When the student who started the class loses their place, there is no class, as when they cancel it (GiveUp): that
  # week is cancelled for everyone, and the third time the entire weekly class. Nobody pays.
  #
  # The payer and the coach are each told (class_place_lost). The payer's email also names money that was taken
  # for it all the same, until staff have settled it (taken_cents).
  #
  # out_of_reach: Airwallex couldn't be reached to hold the money, so nobody is told it was the card, and it isn't one of the 3.
  # unsure: Airwallex couldn't say whether the payer had approved it, so nobody is told that they hadn't, or that nothing
  # was charged. Nor when Airwallex took the money it was only to hold (LeftOverPayment): both read that HiCoach is still
  # checking the payment, and nothing about money once staff have settled it. When it goes back to the card by itself
  # (Payments::PlaceMoneyBack) the payer reads that, and the coach nothing about money.
  class PlaceLost
    def initialize(place, now:, out_of_reach: false, unsure: false)
      @place = place
      @out_of_reach = out_of_reach
      @unsure = unsure
      @now = now
      @class = place.group_class
      @coach = @class.coach_profile
    end

    def call
      CoachLock.with(@coach) do
        next unless @place.reload.status == "confirmed" && @class.reload.to_come?(@now)
        # Its bank approved the payment in the same moment.
        next if @place.card_payments.exists?(status: "held", payer_id: @place.payer_id)

        @taken = money_taken
        known = !@out_of_reach && !@unsure && !@taken
        @approval_shut = known && Payments::ClassHold.approval_shut?(@place, @class)
        @not_approved = known && (@approval_shut || CardPayment.waited_for_approval?(@place, now: @now))
        give_up(@place, reason)
        ended = member.present? && times_lost >= Payments::HoldFailed::SERIES_LIMIT
        leave_weekly_class if ended
        close(ended) if @place.starter?
        tell(ended)
      end
    end

    private

    def reason
      if @out_of_reach then "out_of_reach"
      elsif @approval_shut then "approval_shut"
      elsif @not_approved then "not_approved"
      else "card"
      end
    end

    def give_up(place, reason) = place.update!(status: "cancelled", cancelled_reason: reason, cancelled_at: @now)

    # The money their card paid for the place where it was only to be held, the one staff haven't settled first. Not what
    # went back already, from when they had the place before.
    def money_taken = left_over.order(settled_at: :desc).first
    def left_over = LeftOverPayment.where(card_refund_id: nil).joins(:card_payment).merge(CardPayment.about(@place).where(payer_id: @place.payer_id))

    def member
      @member ||= @class.group_class_series&.members&.confirmed&.find_by(learner_id: @place.learner_id)
    end

    # Since they last joined the weekly class: the member's row changes only then.
    def times_lost
      GroupClassPlace.where(learner_id: @place.learner_id, payer_id: member.payer_id, cancelled_reason: %w[card not_approved approval_shut], cancelled_at: member.updated_at..)
                     .joins(:group_class).where(group_classes: { group_class_series_id: member.group_class_series_id }).count
    end

    def leave_weekly_class
      member.update!(status: "cancelled", cancelled_at: @now)
      GroupClassPlace.confirmed.where(learner_id: @place.learner_id).joins(:group_class)
                     .where(group_classes: { group_class_series_id: member.group_class_series_id, status: "open" })
                     .where("group_classes.starts_at > ?", @now).to_a.each { give_up(_1, nil) }
    end

    def close(whole)
      series = @class.group_class_series if whole
      series&.update!(status: "cancelled")
      classes = series ? series.group_classes.where(status: "open").where("starts_at > ?", @now).to_a : [ @class ]
      Close.call(classes, reason: "starter_card", now: @now, every_week: whole)
    end

    def tell(weekly_ended)
      known = @taken && (@taken.settled? || Payments::PlaceMoneyBack.line([ @place ], @place.payer).present?)
      data = GroupClasses.place_data(@place).merge(payer_name: @place.payer.name, coach_name: @coach.user.name, weekly_ended: weekly_ended,
                                                   keeps_other_weeks: member.present? && !weekly_ended, out_of_reach: @out_of_reach, not_approved: @not_approved, approval_shut: @approval_shut,
                                                   checking: @taken ? !known : @unsure, taken_settled: known || false,
                                                   joined: @class.joined, capacity: @class.capacity, for_everyone: (true if @place.starter?))
      # It doesn't go back by itself: the student's bank is dealing with it.
      money = @taken && !known ? { taken_cents: left_over.open.sum(:amount_cents) } : {}
      Notify.record(user: @place.payer, kind: "class_place_lost", data: { **data, **money })
      Notify.record(user: @coach.user, kind: "class_place_lost", data: data)
      OtherParents.tell_of_class("cancelled", @class, [ OtherParents.place(@class, learner: @place.learner, payer: @place.payer) ], weekly: weekly_ended || nil)
    end
  end
end
