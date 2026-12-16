module GroupClasses
  # A student joins the waiting list of a full class on its page (spec, "The waiting list", Joshua,
  # 11 Dec 2026, and "The waiting list: two choices"), named as when joining the class (Join):
  # themself, children, or both, each with a place in line of their own, and the way they picked
  # (GroupClassWait#way). Joining automatically needs a saved card while payments are on; being told
  # doesn't, as nothing is taken until they join the class. Nothing is held until there is a place.
  # GivePlaces then gives what is open already, so someone who joins the list automatically as a place
  # opens has it at once. A weekly class's list is automatic only.
  class JoinWaitingList < Join
    # way: "automatic" or "tell".
    def initialize(group_class, user, way: "automatic", **)
      super(group_class, user, **)
      @way = group_class.weekly? ? "automatic" : way
    end

    # The learners now in line who weren't. Refused as joining the class is, and: class_wait_way (no
    # way picked), class_list_closed, class_in_line (all of them are in the class or in line already).
    def call
      CoachLock.with(@coach) do
        @class.reload
        check
        refuse("class_wait_way") unless GroupClassWait::WAYS.include?(@way)
        refuse("class_list_closed") unless WaitingList.open?(@class, @now)

        there = (@series ? @series.members : @class.places).confirmed.pluck(:learner_id) + WaitingList.waits(@class).pluck(:learner_id)
        fresh = wanted_learners.reject { there.include?(_1.id) }
        refuse("class_in_line") if fresh.empty?

        fresh.each { GroupClassWait.create!(learner: _1, payer: @user, way: @way, **GroupClassWait.key_for(@class)) }
      end
    end

    private

    def card_needed? = @way == "automatic" && super
  end
end
