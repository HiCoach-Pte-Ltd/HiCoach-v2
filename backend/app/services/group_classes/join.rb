module GroupClasses
  # A student joins a group class on its page (spec, "Group classes", answers of 8 Dec 2026).
  #
  # - Anyone with the link can join while there is space. The account joins for itself, for one or
  #   more children (a parent takes a place for each child who joins), or both; each learner has one
  #   place. A child is found by name among the account's children, or added to them with the birth
  #   year given beside the name (Children.find_or_add): a new child needs one (child_birth_year).
  # - The first student to join takes the coach's time for the class: every request waiting for that
  #   time is declined and a lesson link there closes (Requests::DeclineCompeting), as when a lesson
  #   is confirmed. If the time has been taken meanwhile (a confirmed lesson, a series' held week, a
  #   holiday or another class), the class closes as taken instead and the coach is told (class_taken).
  # - Each learner joins the coach's students, and the coach is told (class_joined).
  # - Someone who cancelled late pays nothing once their place is taken (LateCancel.free_taken).
  # - A place that opens in a full class goes to its waiting list first: while someone in line is to
  #   be given it automatically, the class is still full for anyone else (WaitingList.ahead?). A place
  #   that only people who asked to be told wait for goes to whoever joins or takes it first.
  # - A weekly class (spec, "Weekly classes") is joined as a whole: group_class is its next class to
  #   come, and each learner becomes a member with a place in every week's class made so far and
  #   still to start (ExtendWeekly gives members their places in the weeks made later). So there must
  #   be space every week, not only in the next class. Its time is held already, so it never closes
  #   as taken.
  #
  # - A weekly class with a monthly price can be joined paying by the month (monthly): Subscribe then
  #   takes the money and gives the places.
  #
  # While payments are on (spec, "Paying per class, the hold"), joining needs a saved card, and an
  # account that owes for something it had can't join. For a class within 6 days each learner's place
  # is "paying" until the card is held for it (Payments::ClassHold), outside the coach's lock because
  # Airwallex can take seconds; they all join together once every one is held, and nobody does when
  # one is declined. When the bank wants to approve a payment the account does that on its own page
  # (Payments::ClassApproval), which then finishes the joining (finish). A place doesn't count until
  # it is joined, so the class can fill up meanwhile: the money is then let go. A later class, and a
  # weekly class's later weeks, are held by ClassPaymentsJob.
  class Join
    NAME_MAX = LessonLinks::Confirm::NAME_MAX

    Result = Data.define(:status, :learners, :place, :month) do
      def initialize(status:, learners: [], place: nil, month: nil) = super
    end

    # Joins everyone this account is paying for in the class, once every one of them is held. Nil
    # while one isn't. Refused as joining is (class_closed, class_full); the money is let go.
    def self.finish(group_class, user, now:) = new(group_class, user, now: now).finish

    # Gives up what this account started and didn't finish: no place, and the holds are let go.
    def self.let_go(group_class, user, now:) = new(group_class, user, now: now).let_go

    # child_birth_years: the birth year typed beside each name, in the same order.
    def initialize(group_class, user, now:, myself: false, child_names: [], child_birth_years: [], monthly: false)
      @class = group_class
      @user = user
      @now = now
      @myself = ActiveModel::Type::Boolean.new.cast(myself) || false
      @monthly = monthly
      years = Array(child_birth_years)
      @children = Array(child_names).each_with_index.map { |name, i| [ name.to_s.strip, years[i] ] }
                                    .reject { _1.first.blank? }.uniq { _1.first.downcase }
      @child_names = @children.map(&:first)
      @coach = group_class.coach_profile
      @series = group_class.group_class_series
    end

    # Result status :joined (learners: those who took a place now), :taken, or :needs_approval
    # (place: the one whose payment the bank wants to approve, or month: the ClassMonth). Raises
    # Requests::Refused (class_not_monthly, class_closed, class_gone, account_stopped, payment_owed,
    # card_needed, class_who, class_name, class_full, child_birth_year, card_declined,
    # card_not_singapore, card_hold_unavailable).
    def call
      result = CoachLock.with(@coach) { start }
      case result.status
      when :paying then pay
      when :subscribing then Subscribe.new(@class, @user, now: @now).call(result.learners)
      else result
      end
    end

    def finish
      result = CoachLock.with(@coach) do
        @class.reload
        places = paying.includes(:learner).order(:created_at, :id).to_a
        next Result.new(status: :joined) if places.empty?
        next unless places.all?(&:held?)
        refuse("class_closed") unless Page.open?(@class, @now)

        next taken if @class.joined.zero? && !@series && !free?
        refuse("class_full") unless room?(places.map(&:learner_id))

        join(places.map(&:learner))
      end
      let_go if result&.status == :taken
      result
    rescue Requests::Refused
      let_go
      raise
    end

    def let_go
      ids = paying.ids
      # In one statement, so a place that has just been joined is never taken back.
      GroupClassPlace.paying.where(id: ids).update_all(status: "cancelled", updated_at: @now)
      CardPayment.open.joins(:group_class_place).where(group_class_places: { id: ids, status: "cancelled" }).find_each do |payment|
        Payments::ReleaseHold.new(payment, now: @now).call
      rescue Payments::Unavailable
        # ClassPaymentsJob lets it go.
        nil
      end
    end

    private

    # Inside the coach's lock: joins at once, or marks the places as being paid for.
    def start
      @class.reload
      check
      in_class = @class.places.confirmed.pluck(:learner_id)
      return taken if in_class.empty? && !@series && !free?

      # Someone in this week only, from the waiting list, can still join a weekly class.
      there = @series ? in_class & members : in_class
      wanted = wanted_learners.reject { there.include?(_1.id) }
      refuse("class_full") unless room?(wanted.map(&:id), behind_the_line: true)
      return Result.new(status: :subscribing, learners: wanted) if @monthly && wanted.any?

      # Back for a week they had given up: the month's payment covers it.
      paid_monthly = @series ? @series.members.monthly.pluck(:learner_id) : []
      back, wanted = wanted.partition { paid_monthly.include?(_1.id) }
      join(back) if back.any?
      fresh = wanted.reject { in_class.include?(_1.id) }
      return join(wanted) unless fresh.any? && Payments::ClassHold.due?(@class, @now)

      # Someone in an earlier try that wasn't finished, and not in this one.
      paying.where.not(learner: fresh).update_all(status: "cancelled", updated_at: @now)
      fresh.each { @class.places.find_or_initialize_by(learner: _1).update!(payer: @user, status: "paying", updated_at: @now) }
      Result.new(status: :paying)
    end

    # Whether there is space for these learners, this week and, for those new to a weekly class, every
    # week. behind_the_line: and nobody on the waiting list goes first.
    def room?(learner_ids, behind_the_line: false)
      return true if learner_ids.empty?

      new_here = learner_ids - @class.places.confirmed.pluck(:learner_id)
      new_ones = learner_ids - members
      return false if new_here.size > WaitingList.spaces(@class) || (@series && new_ones.size > WaitingList.spaces_every_week(@series))

      !(behind_the_line && WaitingList.ahead?(@class, @now))
    end

    # Who has a place every week; nobody in a one-off class.
    def members = @series ? @series.members.confirmed.pluck(:learner_id) : []

    def check
      refuse("class_closed") unless Page.open?(@class, @now)
      refuse("class_not_monthly") if @monthly && @series&.monthly_price_cents.nil?
      refuse("class_gone") if Hiding.hidden_from?(@class, @user, now: @now)
      refuse("coach_off") unless Identity::Access.bookable?(@class.coach_profile)
      refuse("account_stopped") if BookingStop.stopped?(@user)
      refuse("payment_owed", "class_payment_owed") if Payments.on? && UnpaidCharge.owing_by?(@user)
      refuse("card_needed", card_refusal) if card_needed? && !WaitingList.card?(@user, @now)
      refuse("class_who") unless @myself || @child_names.any?
      refuse("class_name") if @child_names.any? { _1.length > NAME_MAX }
    end

    # Joining the waiting list to be told of a place needs no card yet (JoinWaitingList).
    def card_needed? = true
    def card_refusal = "class_card_needed"

    # The places this account is paying for in this class.
    def paying = @class.places.paying.where(payer: @user)

    # Holds the card for each place, then joins.
    def pay
      waiting = nil
      paying.order(:created_at, :id).each do |place|
        payment = Payments::ClassHold.new(place, now: @now).call
        # No payment: the login isn't a customer at Airwallex yet, which adding a card makes it.
        refuse("card_needed", "class_card_needed") if payment.nil?
        next if payment.held?

        refuse("card_declined", "class_card_declined") unless payment.status == "needs_action"
        waiting ||= place
      end
      return Result.new(status: :needs_approval, place: waiting) if waiting

      finish || refuse("card_hold_unavailable")
    rescue Payments::Unavailable
      let_go
      refuse("card_hold_unavailable")
    rescue Requests::Refused
      let_go
      raise
    end

    # Inside the coach's lock: these learners take their places.
    def join(learners)
      TakePlaces.call(learners, payer: @user, classes: classes_joined, now: @now, every_week: @series.present?) if learners.any?
      tell_coach(learners, @class.joined) if learners.any?
      Result.new(status: :joined, learners: learners)
    end

    def free?
      Requests::TimeCheck.refuse_unless_free!(@coach, @class.starts_at, @class.ends_at, except_class: @class)
      true
    rescue Requests::Refused
      false
    end

    def taken
      @class.update!(status: "taken")
      Notify.record(user: @coach.user, kind: "class_taken", data: class_data)
      Result.new(status: :taken)
    end

    # The account's own learner, then each child named.
    def wanted_learners
      own = Learner.find_by(user: @user) || Learner.create!(user: @user, name: @user.name) if @myself
      [ own, *@children.map { |name, year| Children.find_or_add(@user, name: name, birth_year: year, now: @now) } ].compact
    end

    # The class itself, or every week of a weekly class that is open and still to start.
    def classes_joined
      return [ @class ] unless @series

      @classes_joined ||= @series.group_classes.where(status: "open").where("starts_at > ?", @now).order(:starts_at).to_a
    end

    def tell_coach(learners, joined)
      Notify.record(user: @coach.user, kind: "class_joined",
                    data: class_data.merge(learner_names: learners.map(&:name), payer_name: @user.name, joined: joined,
                                           capacity: @class.capacity))
    end

    def class_data
      { group_class_id: @class.id, title: @class.shown_title, starts_at: @class.starts_at.in_time_zone.iso8601 }
    end

    # sentence: the Copy for it, when it isn't the code's own.
    def refuse(code, sentence = code)
      raise Requests::Refused.new(code, Copy.refusal(sentence))
    end
  end
end
