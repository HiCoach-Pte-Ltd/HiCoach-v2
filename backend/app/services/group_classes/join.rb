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
  #   be given it, the class is still full for anyone else (WaitingList.ahead?).
  # - A weekly class (spec, "Weekly classes") is joined as a whole: group_class is its next class to
  #   come, and each learner becomes a member with a place in every week's class made so far and
  #   still to start (ExtendWeekly gives members their places in the weeks made later). So there must
  #   be space every week, not only in the next class. Its time is held already, so it never closes
  #   as taken. A later week they are away for (StudentHolidays) gives them no place, as when it is made
  #   during a holiday they had already set (ExtendWeekly).
  # - A member who gave up a week and joins again only comes back to it (weeks_back): the parent who
  #   booked the weekly class goes on paying for it. When the other parent adds them back, only that
  #   one week is theirs to pay for. That holds when the weekly place ends meanwhile, before the bank approves
  #   the payment (GroupClassPlace#one_week) or after the page said so (one_week): joining never gives more
  #   than was asked for.
  #
  # The page sends back what it said of the class (shown: Page.shown). When the coach has changed the price or place since,
  # or it is about another week by now, nobody joins: they read what it is now and press again. The same when another card
  # pays than the one it named (shown_card).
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

    Result = Data.define(:status, :learners, :place) do
      def initialize(status:, learners: [], place: nil) = super
    end

    # Joins everyone this account is paying for in the class, once every one of them is held. Nil
    # while one isn't. Refused as joining is (class_closed, class_full); the money is let go.
    def self.finish(group_class, user, now:) = new(group_class, user, now: now).finish

    # Gives up what this account started and didn't finish: no place, and the holds are let go.
    def self.let_go(group_class, user, now:) = new(group_class, user, now: now).let_go

    # When an account that hasn't finished joining is let go (ClassPaymentsJob): 15 minutes after the last thing it did.
    # places: those it is joining with.
    def self.finish_by(places)
      [ *places.map(&:updated_at), CardPayment.where(group_class_place: places).maximum(:updated_at) ].compact.max + CardHoldsJob::LEFT_BEHIND_AFTER
    end

    # The learners with a place in this class now: for a weekly class, those who are also members, as joining counts
    # them (someone in this week only, from the waiting list, can still join). The class screen marks them.
    def self.in_ids(group_class)
      confirmed = group_class.places.confirmed.pluck(:learner_id)
      series = group_class.group_class_series
      series ? confirmed & members_on(group_class).map(&:learner_id) : confirmed
    end

    # The members of its weekly class who come to this class: not one who cancelled the entire series and
    # keeps their place until a day before it (leaves_on).
    def self.members_on(group_class)
      date = group_class.starts_at.in_time_zone.to_date
      group_class.group_class_series.members.confirmed.includes(:learner).select { _1.there_on?(date) }
    end

    # child_birth_years: the birth year typed beside each name, in the same order. one_week: the ids of the
    # learners the page said this week only for (Page#one_week_ids), one_week_class: the id of that week's class.
    # Once it has started the next class is another week, which they never asked for: class_closed.
    def initialize(group_class, user, now:, myself: false, child_names: [], child_birth_years: [], one_week: [], one_week_class: nil, shown: nil, shown_card: nil)
      @class = group_class
      @user = user
      @now = now
      @myself = ActiveModel::Type::Boolean.new.cast(myself) || false
      years = Array(child_birth_years)
      @children = Array(child_names).each_with_index.map { |name, i| [ name.is_a?(String) ? name.strip : "", years[i] ] }
                                    .reject { _1.first.blank? }.uniq { _1.first.downcase }
      @child_names = @children.map(&:first)
      @coach = group_class.coach_profile
      @series = group_class.group_class_series
      @one_week = Array(one_week).map(&:to_s)
      @one_week_class = one_week_class
      @shown = shown
      @shown_card = shown_card
    end

    # Result status :joined (learners: those who took a place now), :taken, or :needs_approval
    # (place: the one whose payment the bank wants to approve). Raises
    # Requests::Refused (shown_changed, class_closed, class_gone, account_stopped, payment_owed,
    # card_needed, class_who, class_name, class_full, child_birth_year, card_declined,
    # card_not_singapore, card_hold_unavailable).
    def call
      result = CoachLock.with(@coach) { start }
      result.status == :paying ? pay : result
    end

    def finish
      result = CoachLock.with(@coach) do
        @class.reload
        places = paying.includes(:learner).order(:created_at, :id).to_a
        next Result.new(status: :joined) if places.empty?
        next unless places.all?(&:held?)
        refuse("class_closed") unless Page.open?(@class, @now)

        next taken if @class.joined.zero? && !@series && !free?
        @one_week = places.select(&:one_week).map(&:learner_id)
        refuse_full(places.map(&:learner_id)) unless room?(places.map(&:learner_id))

        join(places.map(&:learner))
      end
      let_go if result&.status == :taken
      result
    rescue Requests::Refused
      let_go
      raise
    end

    # A place they cancelled late and still pay for keeps its hold.
    def let_go
      ids = paying.ids
      # In one statement, so a place that has just been joined is never taken back.
      GroupClassPlace.paying.where(id: ids).update_all(status: "cancelled", updated_at: @now)
      CardPayment.open.joins(:group_class_place).where(group_class_places: { id: ids, status: "cancelled", late_charge_cents: nil }).find_each do |payment|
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
      @one_week &= offered_one_week
      in_class = @class.places.confirmed.pluck(:learner_id)
      return taken if in_class.empty? && !@series && !free?

      # Someone asked for one week, who has it already, has nothing more to join.
      there = self.class.in_ids(@class) | (@one_week & in_class)
      wanted = wanted_learners.reject { there.include?(_1.id) }
      ids = wanted.map(&:id)
      # Nobody new since their payment started: the same press again, whose answer was lost.
      check_shown("class_changed", :shown_to_join) if (ids - paying.pluck(:learner_id)).any?
      check_shown_card if ids.any?
      refuse_full(ids) unless room?(ids, behind_the_line: true)

      # Back for a week they had given up, of a month paid before monthly payments were taken out:
      # that payment covers it.
      paid_monthly = ClassMonthShare.of_paid_months.where(group_class: @class).pluck("class_months.learner_id")
      back, wanted = wanted.partition { paid_monthly.include?(_1.id) }
      join(back) if back.any?
      fresh = wanted.reject { in_class.include?(_1.id) }
      return join(wanted) unless fresh.any? && Payments::ClassHold.due?(@class, @now)

      # Someone in an earlier try that wasn't finished, and not in this one.
      paying.where.not(learner: fresh).update_all(status: "cancelled", updated_at: @now)
      fresh.each { @class.place_for(_1, @user).update!(payer: @user, status: "paying", one_week: one_week?(_1), updated_at: @now) }
      Result.new(status: :paying)
    end

    # Who can have been offered one week: a student another account booked every week, and someone in line once the
    # list gives nobody a place any more (WaitingList.join_this_week). Also when they are in line no longer (the form
    # sent twice, or by the child's other parent) and when a place every week came free since: they asked for this week.
    def offered_one_week
      return [] unless @series

      waited = WaitingList.gives?(@class, @now) ? [] : GroupClassWait.where(group_class: @class).pluck(:learner_id)
      @series.members.where.not(payer: @user).pluck(:learner_id) | waited
    end

    # Whether there is space for these learners, this week and, for those new to a weekly class, every
    # week. behind_the_line: and nobody on the waiting list goes first.
    def room?(learner_ids, behind_the_line: false)
      return true if learner_ids.empty?

      return false unless room_this_week?(learner_ids) && room_every_week?(learner_ids)

      !(behind_the_line && WaitingList.ahead?(@class, @now))
    end

    def refuse_full(ids)
      weekly = room_this_week?(ids) && !room_every_week?(ids)
      refuse("class_full", weekly ? "class_full_weekly" : (ids.one? ? "class_full_one" : "class_full"))
    end

    def room_this_week?(learner_ids) = (learner_ids - @class.places.confirmed.pluck(:learner_id)).size <= WaitingList.spaces(@class)
    def room_every_week?(learner_ids) = @series.nil? || (learner_ids - members - @one_week).size <= WaitingList.spaces_every_week(@series)

    # Who has a place every week; nobody in a one-off class.
    def members = @series ? @series.members.confirmed.pluck(:learner_id) : []

    def check
      refuse("class_closed") unless Page.open?(@class, @now)
      refuse("class_closed") if @one_week.any? && @one_week_class != @class.id
      refuse("class_own") if @class.coach_profile.user_id == @user.id
      refuse("class_gone") if Hiding.hidden_from?(@class, @user, now: @now)
      refuse("coach_off") unless Identity::Access.bookable?(@class.coach_profile)
      refuse("account_stopped") if BookingStop.stopped?(@user)
      refuse("payment_owed", "class_payment_owed") if Payments.on? && UnpaidCharge.owing_by?(@user)
      check_card if Payments.on? && !@user.usable_card(@now.in_time_zone.to_date)
      refuse("class_who") unless @myself || @child_names.any?
      refuse("class_name") if @child_names.any? { _1.length > NAME_MAX }
    end

    def check_card = refuse("card_needed", "class_card_needed")

    # After those who have what they asked for already are left out: a press sent again reads its first answer.
    def check_shown(sentence, of) = (Shown.check!(@shown, Page.public_send(of, @class, @now), Copy.refusal(sentence)) if @shown)

    # Also while a payment waits: pressed again, a card saved since would pay in its place.
    def check_shown_card
      Shown.check_card!(@shown_card, @user.usable_card(@now.in_time_zone.to_date)) if Payments.on?
    end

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

    # Inside the coach's lock: these learners take their places. For someone in the weekly class already
    # that is never joining it anew, which would make this account the payer of every week.
    def join(learners)
      back = @series ? self.class.members_on(@class).select { learners.include?(_1.learner) } : []
      back.each { TakePlaces.call([ _1.learner ], payer: @user, classes: weeks_back(_1), now: @now) }
      new_here = learners - back.map(&:learner)
      this_week, new_here = new_here.partition { one_week?(_1) }
      TakePlaces.call(this_week, payer: @user, classes: [ @class ], now: @now) if this_week.any?
      new_here.each { TakePlaces.call([ _1 ], payer: @user, classes: classes_there(_1), now: @now, every_week: @series.present?) }
      if learners.any?
        every_week = @series.present? && new_here == learners
        tell_coach(learners, @class.joined, every_week: every_week)
        OtherParents.tell_of_class("booked", @class, learners.map { OtherParents.place(@class, learner: _1, payer: @user) }, by: @user, weekly: every_week || nil)
      end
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

    # Whether joining is for this week of the weekly class only: they are booked every week.
    def one_week?(learner)
      @series.present? && (@one_week.include?(learner.id) || self.class.members_on(@class).any? { _1.learner_id == learner.id })
    end

    # The weeks a member of the weekly class gets back: this one, and for the parent who pays for the
    # weekly class every other one given up too. A week they have a place in stays with whoever pays for it.
    def weeks_back(member)
      return [ @class ] unless member.payer_id == @user.id

      there = GroupClassPlace.confirmed.where(group_class: classes_joined, learner_id: member.learner_id).pluck(:group_class_id)
      [ @class ] | classes_there(member.learner).select { !there.include?(_1.id) && member.there_on?(_1.starts_at.in_time_zone.to_date) }
    end

    # The class itself, or every week of a weekly class that is open and still to start.
    def classes_joined
      return [ @class ] unless @series

      @classes_joined ||= @series.group_classes.where(status: "open").where("starts_at > ?", @now).order(:starts_at).to_a
    end

    # classes_joined without the later weeks this learner is away for. The class on the page stays: they asked for it.
    def classes_there(learner)
      classes_joined.select { _1 == @class || StudentHolidays.away_ids([ learner.id ], @coach, _1.starts_at.in_time_zone.to_date).empty? }
    end

    # every_week: they all joined the weekly class, not one week of it.
    def tell_coach(learners, joined, every_week:)
      Notify.record(user: @coach.user, kind: "class_joined",
                    data: class_data.merge(title: every_week ? @class.every_week_title : @class.shown_title, learner_names: learners.map(&:name), payer_name: @user.name, joined: joined,
                                           capacity: @class.capacity, every_week: every_week))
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
