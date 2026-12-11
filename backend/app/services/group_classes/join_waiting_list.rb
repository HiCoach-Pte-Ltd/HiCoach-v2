module GroupClasses
  # A student joins the waiting list of a full class on its page (spec, "The waiting list", Joshua,
  # 11 Dec 2026), named as when joining the class (Join): themself, children, or both, each with a
  # place in line of their own. It needs a saved card while payments are on, and nothing is held
  # until there is a place. GivePlaces then gives what is open already, so someone who joins the list
  # as a place opens has it at once.
  class JoinWaitingList < Join
    # The learners now in line who weren't. Refused as joining the class is, and: class_list_closed,
    # class_in_line (all of them are in the class or in line already).
    def call
      CoachLock.with(@coach) do
        @class.reload
        check
        refuse("class_list_closed") unless WaitingList.open?(@class, @now)

        there = (@series ? @series.members : @class.places).confirmed.pluck(:learner_id) + WaitingList.waits(@class).pluck(:learner_id)
        fresh = wanted_learners.reject { there.include?(_1.id) }
        refuse("class_in_line") if fresh.empty?

        fresh.each { GroupClassWait.create!(learner: _1, payer: @user, **(@series ? { group_class_series: @series } : { group_class: @class })) }
      end
    end
  end
end
