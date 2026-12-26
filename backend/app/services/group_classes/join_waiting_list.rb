module GroupClasses
  # A student joins the waiting list of a full class on its page (spec, "The waiting list: two
  # choices", Joshua, 11 Dec 2026), named as when joining the class (Join): themself, children, or
  # both, each with a place in line of their own. way is GroupClassWait's: "automatic" or "tell".
  # "automatic" needs a saved card while payments are on, as joining the class does; "tell" doesn't, because the
  # person joins the class themself later (Joshua, 21 Dec 2026). Nothing is held until someone who picked
  # "automatic" has a place. GivePlaces then gives what is open already, so
  # someone who joins the list as a place opens has it at once, or is told of it.
  class JoinWaitingList < Join
    def initialize(group_class, user, way:, **)
      super(group_class, user, **)
      @way = way
    end

    # Who has a place in this class already, for the waiting list: anyone with this week's place, a member or not.
    def self.in_ids(group_class) = group_class.places.confirmed.pluck(:learner_id)

    # The learners now in line who weren't. Refused as joining the class is, and: class_way,
    # class_list_closed, class_in_line (all of them are in the class or in line already), shown_changed.
    def call
      refuse("class_way") unless GroupClassWait::WAYS.include?(@way)

      CoachLock.with(@coach) do
        @class.reload
        check
        # The page was about another week, which has started: its list isn't this one's.
        refuse("class_closed") if @one_week_class.present? && @one_week_class != @class.id
        refuse("class_list_closed") unless WaitingList.gives?(@class, @now)

        there = self.class.in_ids(@class) + WaitingList.waits(@class).pluck(:learner_id)
        fresh = wanted_learners.reject { there.include?(_1.id) }
        refuse("class_in_line") if fresh.empty?
        check_shown("class_wait_changed", :shown)
        check_shown_card if card_pays?

        fresh.each { GroupClassWait.create!(group_class: @class, learner: _1, payer: @user, way: @way) }
      end
    end

    # Everyone named is on this class's list for this family already, or was given their place from it (a place that was
    # open is given at once): after class_in_line, the same call sent twice.
    def in_line_already?
      line = GroupClassWait.where(group_class: @class, status: %w[waiting given], id: Family.waits(@user).select(:id)).includes(:learner).map(&:learner)
      (!@myself || line.any? { _1.user_id == @user.id }) && @child_names.all? { |name| line.any? { _1.user_id.nil? && _1.name.casecmp?(name) } }
    end

    private

    def check_card = (refuse("card_needed", "class_wait_card_needed") if card_pays?)
    def card_pays? = @way == "automatic"
  end
end
