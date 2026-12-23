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
  # The payer and the coach are each told (class_place_lost).
  #
  # out_of_reach: Airwallex couldn't be reached to hold the money, so nobody is told it was the card.
  # unsure: Airwallex couldn't say whether the payer had approved it, so nobody is told that they hadn't.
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

        @not_approved = !@out_of_reach && !@unsure && CardPayment.waited_for_approval?(@place, now: @now)
        give_up(@place, if @out_of_reach then "out_of_reach" elsif @not_approved then "not_approved" else "card" end)
        ended = member.present? && times_lost >= Payments::HoldFailed::SERIES_LIMIT
        leave_weekly_class if ended
        close(ended) if @place.starter?
        tell(ended)
      end
    end

    private

    def give_up(place, reason) = place.update!(status: "cancelled", cancelled_reason: reason, cancelled_at: @now)

    def member
      @member ||= @class.group_class_series&.members&.confirmed&.find_by(learner_id: @place.learner_id)
    end

    # Since they last joined the weekly class: the member's row changes only then.
    def times_lost
      GroupClassPlace.where(learner_id: @place.learner_id, payer_id: member.payer_id, cancelled_reason: GroupClassPlace::LOST, cancelled_at: member.updated_at..)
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
      data = GroupClasses.place_data(@place).merge(payer_name: @place.payer.name, coach_name: @coach.user.name, weekly_ended: weekly_ended,
                                                   keeps_other_weeks: member.present? && !weekly_ended, out_of_reach: @out_of_reach, not_approved: @not_approved,
                                                   joined: @class.joined, capacity: @class.capacity, for_everyone: (true if @place.starter?))
      [ @place.payer, @coach.user ].each { Notify.record(user: _1, kind: "class_place_lost", data: data) }
    end
  end
end
