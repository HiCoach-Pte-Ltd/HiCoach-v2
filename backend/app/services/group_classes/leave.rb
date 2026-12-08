module GroupClasses
  # A student gives up a place in a group class (spec, "Leaving and cancelling a class", 8 Dec
  # 2026): any time before the class starts, for one learner the account pays for. For a weekly
  # class the student chooses:
  #   this_class  that week only: they keep their place in every other week.
  #   every_week  the entire series: their place in every week still to come goes, and they are no
  #               longer a member, so later weeks are made without them.
  # A one-off class is always this_class. Nothing is charged until payments are built; late-leaving
  # charges are decided with them. The coach is told (class_left). A one-off class with nobody left
  # in it holds no time again. The student can join again while the class is open.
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
        member = @series.members.confirmed.find_by(payer: @user, learner_id: @learner_id) if @scope == "every_week"
        refuse("class_no_place") if places.empty? && member.nil?

        places.each { _1.update!(status: "cancelled", cancelled_at: @now) }
        member&.update!(status: "cancelled", cancelled_at: @now)
        tell_coach(places.first&.learner || member.learner)
        places
      end
    end

    private

    # This class's place, or for the entire series the place in every week still to come.
    def places_to_give_up
      classes = @scope == "every_week" ? @series.group_classes.where(status: "open").where("starts_at > ?", @now) : [ @class ]
      GroupClassPlace.confirmed.where(group_class: classes, payer: @user, learner_id: @learner_id).includes(:learner).to_a
    end

    def tell_coach(learner)
      Notify.record(user: @coach.user, kind: "class_left",
                    data: { group_class_id: @class.id, title: @class.shown_title, starts_at: @class.starts_at.in_time_zone.iso8601,
                            learner_name: learner.name, payer_name: @user.name, every_week: @scope == "every_week",
                            joined: @class.joined, capacity: @class.capacity })
    end

    def refuse(code)
      raise Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
