module GroupClasses
  # Cancels group classes for one reason (GroupClass::CANCEL_REASONS) and tells each payer with a
  # place in them once (class_cancelled), whatever the number of classes or of their children in
  # them, and each who cancelled late and now pays nothing. Nobody is charged (spec, "Group classes",
  # answers of 8 Dec 2026): ClassPaymentsJob lets the cards' holds go. A cancelled class holds
  # no time: for a week of a weekly class the time is free that week. The students keep their rows,
  # so a cancelled class still says who was in it. Someone who pays monthly gets the class's share back,
  # unless it was for the weather (Subscriptions.give_back), and is told even when they have no place in it: they
  # gave that week up, and the other parent may have taken it. Its waiting list ends (WaitingList.close).
  # Run it inside the coach's lock.
  module Close
    # every_week: the classes are every class still to come of a weekly class the coach cancelled.
    # detail: why the coach can't make it (Cancellation::DETAILS), and note: the coach's own words;
    # both optional, kept on each class and sent to the students.
    # except: the places of the student who started the class and cancelled it, who isn't told.
    # A block gets each payer and what the notice says, and returns true when it tells them itself (a holiday that
    # takes their lessons too).
    # Returns the names of the payers told, in the order they joined.
    def self.call(classes, reason:, now:, every_week: false, note: nil, detail: nil, except: [], &told_with)
      classes = classes.select { _1.status == "open" }.sort_by(&:starts_at)
      return [] if classes.empty?

      WaitingList.close(classes, reason: reason, every_week: every_week, now: now)
      places = GroupClassPlace.paid_for.where(group_class_id: classes.map(&:id)).where.not(id: except).includes(:learner, :payer)
                              .order(:created_at, :id).to_a
      classes.each do |group_class|
        group_class.update!(status: "cancelled", cancelled_reason: reason, cancelled_detail: detail, cancelled_note: note, cancelled_at: now)
      end
      back = Subscriptions.give_back(classes, reason: reason, now: now)
      seats = seats(places) | paid_for_seats(classes, back, except)
      by_id = classes.index_by(&:id)
      OtherParents.tell_of_class("cancelled", classes.first, seats.map { OtherParents.place(by_id[_1.group_class_id], learner: _1.learner, payer: _1.payer) },
                                 told: seats.map(&:payer), weekly: every_week || nil)
      seats.group_by(&:payer).map do |payer, mine|
        tell(payer, mine, classes, reason: reason, every_week: every_week, note: note, detail: detail, back_cents: back[payer.id], &told_with)
        payer.name
      end
    end

    # What someone is told about: whose class, and who pays.
    Seat = Data.define(:payer, :group_class_id, :learner)

    def self.seats(places) = places.map { Seat.new(payer: _1.payer, group_class_id: _1.group_class_id, learner: _1.learner) }

    # The classes a paid month covered, whose share goes back. Not those of the one who cancelled.
    def self.paid_for_seats(classes, back, except)
      return [] if back.empty?

      own = except.map { [ _1.group_class_id, _1.learner_id ] }
      shares = ClassMonthShare.of_paid_months.where(status: "back", group_class: classes).includes(class_month: %i[payer learner])
      shares.reject { own.include?([ _1.group_class_id, _1.class_month.learner_id ]) }
            .map { Seat.new(payer: _1.class_month.payer, group_class_id: _1.group_class_id, learner: _1.class_month.learner) }
    end

    def self.tell(payer, places, classes, reason:, every_week:, note:, detail:, back_cents:, &told_with)
      mine = classes.select { |c| places.any? { _1.group_class_id == c.id } }
      data = { group_class_id: mine.first.id, title: every_week ? mine.first.every_week_title : mine.first.shown_title, reason: reason, every_week: every_week,
               starts_at: mine.map { _1.starts_at.in_time_zone.iso8601 },
               learner_names: places.map { _1.learner.name }.uniq }
      data[:note] = note if note
      data[:detail] = detail if detail
      data[:month_back_cents] = back_cents if back_cents
      Notify.record(user: payer, kind: "class_cancelled", data: data) unless told_with&.call(payer, data)
    end

    private_class_method :seats, :paid_for_seats, :tell
  end
end
