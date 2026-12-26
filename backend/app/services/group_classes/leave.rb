module GroupClasses
  # A student gives up a place in a group class (spec, "Leaving and cancelling a class", 8 Dec
  # 2026): any time before the class starts, for one learner the account pays for, or a child it
  # is a parent of (Family). For a weekly
  # class the student chooses:
  #   this_class  that week only: they keep their place in every other week.
  #   every_week  the entire series: their place in every week still to come goes, and they are no
  #               longer a member, so later weeks are made without them.
  # Someone with a month paid before monthly payments were taken out keeps their place to the end of
  # it with every_week (Subscriptions.stop). A class they miss isn't refunded.
  # A one-off class is always this_class. Leaving is free until the class's cancellation window closes,
  # and ClassPaymentsJob then lets the card's hold go; after that the place is still paid for
  # (LateCancel). The coach is told (class_left, with what a late one pays), and so is the parent who pays
  # when another parent did it (class_left_by_parent, or class_late_charge for one given up late). A one-off class with
  # nobody left in it holds no time again. The student who started a class cancels it for everyone
  # (GiveUp), and with every_week the whole weekly class. The student can join again while the class is open.
  # The page and the app send back what they said it costs (shown_cost), as for a lesson (Lessons::CancelByStudent): when
  # that has changed since, nothing is given up.
  # Refused: class_started (started, or not open), class_scope, class_no_place, cancel_cost_changed.
  class Leave
    SCOPES = %w[this_class every_week].freeze

    # shown_cost: Page::MyLearner#shown_cost for this scope; nil from an app build that doesn't send it, and then nothing is
    # compared.
    def initialize(group_class, user, learner_id:, scope:, now:, shown_cost: nil)
      @class = group_class
      @user = user
      @learner_id = learner_id.to_s
      @scope = scope.to_s.presence || "this_class"
      @shown_cost = shown_cost.to_s.presence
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
        refuse("cancel_cost_changed") if @shown_cost && @shown_cost != LateCancel.shown_cost(places, now: @now)

        GiveUp.call(places, now: @now, by: @user, whole: (@series if @scope == "every_week" && @learner_id == @series.started_by_id))
        member&.update!(status: "cancelled", cancelled_at: @now)
        tell_coach(places.first || member, places.filter_map(&:late_charge_cents).sum, about: first_class(places))
        tell_payers(places, member)
        tell_other_parents(places, member)
        places
      end
    end

    # The places this login's family gave up already, as call would give them up now, or nil: so the same
    # leave sent twice (the app on a bad connection) can answer as the first did, with nothing more charged
    # or told. For every_week, only once the learner no longer comes every week. A place lost because its
    # payment couldn't be held wasn't given up.
    def given_up
      return unless SCOPES.include?(@scope) && (@series || @scope == "this_class")

      gone = GroupClassPlace.where(id: Family.places(@user).select(:id), learner_id: @learner_id, status: "cancelled", cancelled_reason: nil)
                            .where.not(cancelled_at: nil)
      return unless gone.exists?(group_class_id: @class.id)
      return gone.where(group_class: @class).to_a if @scope == "this_class"
      return if @series.members.confirmed.where(id: Family.members(@user).select(:id)).exists?(learner_id: @learner_id)

      gone.where(group_class: @series.group_classes.where(starts_at: @class.starts_at..)).to_a
    end

    # What the student is told once it is done, on hicoach.app and in the app: "The place is cancelled. Daniel
    # has been told.", and for one week of a weekly class "The place on Wed 23 Dec is cancelled." The second sentence is
    # left out when the class's page, which shows under it, says it already: the family still has a place. left: the
    # places call gave up. shown: the class whose page comes up, on hicoach.app maybe another week's; nil when the app
    # closes it, as the family has no place left. What a late one costs is on its own page, so it is said here when that
    # one doesn't come up. already: it was given up before this press, which changed nothing.
    def notice(left, shown: @class, already: false)
      what =
        if @learner_id == @class.started_by_id then started_class_notice(left)
        elsif @scope == "every_week" then "The entire series is cancelled#{' already' if already}."
        else "The place#{" on #{Copy.day(@class.starts_at)}" if @series} is cancelled#{' already' if already}."
        end
      said = shown ? Page.new(shown, @user, now: @now).then { "#{_1.intro} #{_1.money_back_line}" } : ""
      late = Page.new(@class, @user, now: @now).late_lines unless shown == @class
      [ what, *late, *[ "#{Copy.first_name(@coach.user.name)} has been told.", Payments::PlaceMoneyBack.line(left, @user) ].compact.reject { said.include?(_1) } ].join(" ")
    end

    private

    # The student who started the class cancelled it. A weekly class's page then shows another week, so what
    # this one costs is said here.
    def started_class_notice(left)
      what = @scope == "every_week" ? "The entire series is" : "The class on #{Copy.day(@class.starts_at)} is"
      cents = left.filter_map(&:late_charge_cents).sum
      "#{what} cancelled for everyone.#{" It was late, so #{Copy.money(cents)} is paid for the place." if cents.positive?}"
    end

    # The places given up now, if any: those after the last day paid for.
    def stop(member)
      refuse("class_no_place") if member.leaves_on

      before = Subscriptions.places_after(member, nil, @now)
      last_day = Subscriptions.stop(member, now: @now)
      left = before.select { _1.reload.status == "cancelled" }
      tell_coach(member, left.filter_map(&:late_charge_cents).sum, last_day: last_day)
      left
    end

    # This class's place, or for the entire series the place in every week still to come.
    def places_to_give_up
      classes = @scope == "every_week" ? @series.group_classes.where(status: "open").where("starts_at > ?", @now) : [ @class ]
      GroupClassPlace.confirmed.where(group_class: classes, learner_id: @learner_id)
                     .where(id: Family.places(@user).select(:id)).includes(:learner, :payer).to_a
    end

    # The class the coach is told about: for the entire series the nearest week given up, whichever week the student
    # did it from.
    def first_class(places) = places.map(&:group_class).min_by(&:starts_at) || @class

    # given: the place or the membership given up, which names the learner and who pays.
    # for_everyone: the student who started the class gave up their place, so there is no class.
    # last_day: until when someone with a paid month who cancelled the entire series keeps their place.
    def tell_coach(given, late_cents, about: @class, last_day: nil)
      Notify.record(user: @coach.user, kind: "class_left",
                    data: { group_class_id: about.id, title: @scope == "every_week" ? about.every_week_title : about.shown_title, starts_at: about.starts_at.in_time_zone.iso8601,
                            learner_name: given.learner.name, payer_name: given.payer.name, every_week: @scope == "every_week",
                            joined: about.joined, capacity: about.capacity,
                            for_everyone: (true if given.learner_id == @class.started_by_id),
                            late_charge_cents: (late_cents if late_cents.positive?), last_day: last_day&.iso8601 })
    end

    # Whoever pays for what another parent gave up is told once (spec, "Parents and children": "The parent who
    # pays is told each time the other parent changes their lesson"). Nobody is told of their own, and one place
    # given up late has its own notice, which names the parent (LateCancel.give_up). A week each parent pays
    # for tells each of theirs. every_week: the weekly class is theirs, so no later week comes either.
    # shortcut: nothing for someone with a paid month (stop), since monthly payments were taken out; add it if they return.
    def tell_payers(places, member)
      ([ member&.payer ] + places.map(&:payer)).compact.uniq.without(@user).each do |payer|
        theirs = places.select { _1.payer_id == payer.id }
        every_week = member&.payer_id == payer.id
        late = theirs.any?(&:late_charge_cents)
        next if late && theirs.one? && !every_week

        starts = theirs.map { _1.group_class.starts_at }.sort.presence || [ @class.starts_at ]
        Notify.record(user: payer, kind: "class_left_by_parent",
                      data: { group_class_id: @class.id, title: every_week ? @class.every_week_title : @class.shown_title, starts_at: starts.map { _1.in_time_zone.iso8601 },
                              learner_name: (theirs.first || member).learner.name, parent_name: @user.name, every_week: every_week,
                              for_everyone: (true if @learner_id == @class.started_by_id), charged: late || theirs.any? { !Payments::PlaceMoneyBack.nothing_paid?(_1) },
                              checking: (true if theirs.any? { CardPayment.still_checking?(_1) }) })
      end
    end

    # Not the one who did it, nor whoever pays for a place given up: tell_payers has them.
    def tell_other_parents(places, member)
      children = places.map { OtherParents.place(_1.group_class, learner: _1.learner, payer: _1.payer) }
      children = [ OtherParents.place(@class, learner: member.learner, payer: member.payer) ] if children.empty?
      OtherParents.tell_of_class("cancelled", first_class(places), children, by: @user, told: [ member&.payer, *places.map(&:payer) ],
                                                                             weekly: @scope == "every_week" || nil)
    end

    def refuse(code)
      raise Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
