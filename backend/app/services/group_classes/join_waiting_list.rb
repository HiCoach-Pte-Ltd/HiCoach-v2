module GroupClasses
  # A student joins the waiting list of a full class on its page (spec, "The waiting list: two choices",
  # Joshua, 11 Dec 2026), named as when joining the class (Join): themself, children, or both, each with
  # a place in line of their own, and picks how they wait (way: GroupClassWait::WAYS). "Join
  # automatically" needs a saved card while payments are on; "Tell me when there's a place" doesn't until
  # a place is taken. Nothing is held until there is a place. GivePlaces then gives or says what is open
  # already, so someone who joins the list as a place opens has it, or hears of it, at once.
  class JoinWaitingList < Join
    def initialize(group_class, user, now:, way: "automatic", **who)
      super(group_class, user, now: now, **who)
      @way = way.to_s
    end

    # The learners now in line who weren't, until the class starts. Refused as joining the class is,
    # and: class_way, class_in_line (all of them are in the class or in line already).
    def call
      refuse("class_way") unless GroupClassWait::WAYS.include?(@way)

      CoachLock.with(@coach) do
        @class.reload
        check

        there = @class.places.confirmed.pluck(:learner_id) + WaitingList.waits(@class).pluck(:learner_id)
        fresh = wanted_learners.reject { there.include?(_1.id) }
        refuse("class_in_line") if fresh.empty?

        fresh.each { GroupClassWait.create!(learner: _1, payer: @user, way: @way, **GroupClassWait.key_for(@class)) }
      end
    end

    private

    def card_needed? = @way == "automatic"
    def card_refusal = "class_auto_card"
  end
end
