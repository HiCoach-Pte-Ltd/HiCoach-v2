module GroupClasses
  # A student gives up a place in a group class (spec, "Leaving and cancelling a class", 8 Dec
  # 2026): any time before the class starts, for one learner the account pays for, or a child it
  # is a parent of (Family). For a weekly
  # class the student chooses:
  #   this_class  that week only: they keep their place in every other week.
  #   every_week  the entire series: their place in every week still to come goes, and they are no
  #               longer a member, so later weeks are made without them.
  # Someone who pays monthly stops paying with every_week, and keeps their place to the end of the
  # month they have paid for (Subscriptions.stop). A class they miss isn't refunded.
  # A one-off class is always this_class. Leaving is free until the class's cancellation window closes,
  # and ClassPaymentsJob then lets the card's hold go; after that the place is still paid for
  # (LateCancel). The coach is told (class_left, with what a late one pays). A one-off class with
  # nobody left in it holds no time again. The student who started a class cancels it for everyone
  # (GiveUp), and with every_week the whole weekly class. The student can join again while the class is open.
  # Refused: class_started (started, or not open), class_scope, class_no_place.
  class Leave
    SCOPES = %w[this_class every_week].freeze

    def initialize(group_class, user, learner_id:, scope:, now:)
      @class = group_class
      @user = user
      @learner_id = learner_id.to_s
      @scope = scope.to_s.presence || "this_class"
      @now = now
      @coach = group_class.coach_profile
      @series = group_class.group_class_series
    end

    # The places given up.
    def call
      CoachLock.with(@coach) do
        @class.reload
        refuse("class_scope") unless SCOPES.include?(@scope) && (@series || @scope == "this_class")
        refuse("class_started") unless @class.to_come?(@now)

        places = places_to_give_up
        if @scope == "every_week"
          member = @series.members.confirmed.where(id: Family.members(@user).select(:id)).find_by(learner_id: @learner_id)
        end
        refuse("class_no_place") if places.empty? && member.nil?
        next stop(member) if member&.pays_monthly

        GiveUp.call(places, now: @now, whole: (@series if @scope == "every_week" && @learner_id == @series.started_by_id))
        member&.update!(status: "cancelled", cancelled_at: @now)
        tell_coach(places.first || member, places.filter_map(&:late_charge_cents).sum)
        places
      end
    end

    private

    # The places given up now, if any: those after the last day paid for.
    def stop(member)
      refuse("class_no_place") if member.leaves_on

      before = Subscriptions.places_after(member, nil, @now)
      last_day = Subscriptions.stop(member, now: @now)
      tell_coach(member, 0, last_day: last_day)
      before.select { _1.reload.status == "cancelled" }
    end

    # This class's place, or for the entire series the place in every week still to come.
    def places_to_give_up
      classes = @scope == "every_week" ? @series.group_classes.where(status: "open").where("starts_at > ?", @now) : [ @class ]
      GroupClassPlace.confirmed.where(group_class: classes, learner_id: @learner_id)
                     .where(id: Family.places(@user).select(:id)).includes(:learner, :payer).to_a
    end

    # given: the place or the membership given up, which names the learner and who pays.
    # last_day: until when someone who stopped paying monthly keeps their place.
    def tell_coach(given, late_cents, last_day: nil)
      Notify.record(user: @coach.user, kind: "class_left",
                    data: { group_class_id: @class.id, title: @class.shown_title, starts_at: @class.starts_at.in_time_zone.iso8601,
                            learner_name: given.learner.name, payer_name: given.payer.name, every_week: @scope == "every_week",
                            joined: @class.joined, capacity: @class.capacity,
                            late_charge_cents: (late_cents if late_cents.positive?), last_day: last_day&.iso8601 })
    end

    def refuse(code)
      raise Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
