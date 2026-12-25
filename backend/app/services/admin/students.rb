module Admin
  # Students in the admin panel (spec, "Admin panel sign-in", students piece, decided by Joshua on
  # 9 Dec 2026): every login that isn't a coach or on the staff list. The list (Students.list and
  # rows) and one student's page (Students::Page). Read only; nothing here changes a student.
  module Students
    VIEWS = %w[all credit owes].freeze
    LIST_SIZE = 100
    PAST_SHOWN = 20
    PAST_CREDIT_SHOWN = 5
    # Lessons cancelled before they were ever booked: they count neither as booked nor as cancelled.
    NEVER_BOOKED = %w[request_withdrawn no_answer_from_coach no_answer_from_student another_booking_accepted link_declined].freeze
    # Cancellations that were the student's own choice.
    BY_STUDENT = %w[student student_holiday].freeze

    Row = Struct.new(:user, :children, :coaches, :credit, :owed_cents, :stopped, keyword_init: true)

    # Logins that are students: not coaches, and not on the staff list now. Someone taken off it is one again, with
    # their lessons, credit and what they owe.
    def self.all
      staff = StaffMember.active.where.not(user_id: nil).select(:user_id)
      User.where.not("'coach' = ANY(roles)").where.not(id: staff)
    end

    # The list's users, newest first: view "credit" (credit left to book with), "owes" (an unpaid
    # lesson) or "all"; query matches the name, email or WhatsApp number, or a child's name.
    def self.list(view:, query:, today:)
      scope = all
      scope = scope.where(id: with_credit(today).select(:payer_id)) if view == "credit"
      scope = scope.where(id: UnpaidCharge.owing.select(:payer_id)) if view == "owes"
      scope = People.search(query, scope: scope).or(scope.where(id: parents_of(query))) if query.present?
      scope.order(created_at: :desc).limit(LIST_SIZE)
    end

    # The parents of the children whose name has the query in it.
    def self.parents_of(query)
      children = Learner.where("name ILIKE ?", "%#{Learner.sanitize_sql_like(query)}%").select(:id)
      GuardianLink.where(learner_id: children).select(:parent_id)
    end

    # Credit that can still be booked with today and has minutes left (CreditBatch#left_minutes, in SQL).
    def self.with_credit(today)
      CreditBatch.bookable(today).where(<<~SQL.squish)
        credit_batches.minutes - credit_batches.paid_back_minutes > COALESCE((SELECT SUM(credit_uses.minutes) FROM credit_uses
          WHERE credit_uses.credit_batch_id = credit_batches.id AND credit_uses.status <> 'returned'), 0)
      SQL
    end

    # One Row for each user: their children, coaches, credit lines and what they owe.
    def self.rows(users, today:)
      ids = users.map(&:id)
      children = GuardianLink.where(parent_id: ids).includes(:learner).group_by(&:parent_id)
      coaches = CoachStudent.where(payer_id: ids).includes(coach_profile: :user).group_by(&:payer_id)
      credit = with_credit(today).where(payer_id: ids).includes(:sport, :credit_uses, coach_profile: :user).group_by(&:payer_id)
      owed = UnpaidCharge.owing.where(payer_id: ids).group(:payer_id).sum(:amount_cents)
      stopped = BookingStop.standing.where(user_id: ids).pluck(:user_id).to_set
      users.map do |user|
        Row.new(user: user, children: (children[user.id] || []).map { _1.learner.name }.uniq,
                coaches: (coaches[user.id] || []).map { _1.coach_profile.user.name }.uniq,
                credit: credit_lines(credit[user.id] || []), owed_cents: owed.fetch(user.id, 0),
                stopped: stopped.include?(user.id))
      end
    end

    # "3 h of tennis with Daniel Reyes, expires 1 Oct 2027": the minutes left with one coach for one
    # sport, and the soonest expiry among them.
    def self.credit_lines(batches)
      batches.group_by { [ _1.coach_profile, _1.sport ] }.map do |(coach, sport), group|
        "#{Copy.duration(group.sum(&:left_minutes))} of #{sport.name.downcase} with #{coach.user.name}, " \
          "expires #{Copy.day_year(group.map(&:expires_on).min)}"
      end
    end

    # Where a batch of credit came from: "10 h package", "Weather credit" ...
    ORIGINS = { "weather" => "Weather credit", "waiver" => "Waived by the coach", "refund" => "Given back by the coach",
                "decision" => "Given back by HiCoach", "moved" => "Moved from the old app",
                "taken_early" => "Paid before a cancelled lesson",
                "coach_cancelled" => "Expired credit, the coach cancelled" }.freeze

    def self.origin(batch)
      batch.source == "package" ? "#{Copy.duration(batch.minutes)} package" : ORIGINS.fetch(batch.source, batch.source)
    end

    # What became of a batch with nothing left to book with: [ "2 h used", "1 h ended" ].
    # Minutes taken back are a dispute's (Packages::Chargeback), or went back when the coach was removed (Packages::PayBack).
    def self.gone_to(batch, today)
      used, booked = batch.credit_uses.reject(&:returned?).partition { _1.status == "used" }.map { |uses| uses.sum(&:minutes) }
      by_bank = batch.package_purchase&.card_disputes.to_a.sum(&:credit_minutes)
      { "used by lessons" => used, "kept for booked lessons" => booked,
        "#{batch.given_up_at ? 'given up when they closed their account' : 'ended'}, not used" => (batch.given_up_at || batch.expires_on < today ? batch.left_minutes : 0),
        "taken when their bank took the payment back" => by_bank,
        "turned back into money, see Payments" => batch.paid_back_minutes - by_bank }
        .filter_map { |what, minutes| "#{Copy.duration(minutes)} #{what}" if minutes.positive? }
    end

    # One student's page.
    class Page
      def initialize(user, now:)
        @user = user
        @now = now
        @today = now.in_time_zone.to_date
      end

      attr_reader :user

      def children = @children ||= GuardianLink.where(parent: user).includes(:learner).map(&:learner).uniq

      # The children's other parents, by child.
      def other_parents
        @other_parents ||= GuardianLink.where(learner: children).where.not(parent: user).includes(:parent)
                                       .group_by(&:learner_id).transform_values { |links| links.map(&:parent) }
      end

      def coaches = @coaches ||= CoachStudent.where(payer: user).includes(:learner, coach_profile: :user).order(:joined_on)

      def credit = @credit ||= Students.with_credit(@today).where(payer: user).includes(:sport, :credit_uses, coach_profile: :user)

      # The rest of it, with nothing left to book with, the newest first: used, kept for booked lessons, ended or taken back.
      def past_credit
        @past_credit ||= CreditBatch.where(payer: user).where.not(id: Students.with_credit(@today).select(:id))
                                    .includes(:sport, :credit_uses, coach_profile: :user, package_purchase: :card_disputes)
                                    .order(added_at: :desc, id: :desc).to_a
      end

      def gone_to(batch) = Students.gone_to(batch, @today)

      # The stop standing now, if any, and every stop, newest first.
      def stop = stops.find { _1.lifted_at.nil? }
      def stops = @stops ||= BookingStop.where(user: user).includes(:stopped_by, :lifted_by).order(stopped_at: :desc).to_a

      # Each time staff extended one of their credits' expiry, newest first.
      def extensions
        @extensions ||= CreditExtension.joins(:credit_batch).where(credit_batches: { payer_id: user.id })
                                       .includes(:staff, credit_batch: [ :sport, { coach_profile: :user } ]).order(created_at: :desc)
      end

      # The latest day a credit can be extended to (Admin::ExtendCredit).
      def extend_until = @today + ExtendCredit::LONGEST

      def cards = @cards ||= user.payment_cards.order(created_at: :desc)

      def payments = @payments ||= StudentPayments.new(user)

      def owed
        @owed ||= UnpaidCharge.owing.where(payer: user).includes(:lesson, :package_purchase, group_class_place: :group_class).order(:created_at)
      end

      def chats = @chats ||= Conversation.where(person: user).includes(coach_profile: :user).order(Arel.sql("last_message_at DESC NULLS LAST"))

      def upcoming = @upcoming ||= lessons.where(status: Lesson::OPEN_STATUSES).where("lessons.starts_at > ?", @now).order(:starts_at)

      # Those that have started, and one still ahead that was cancelled with a charge, as in the student's own history.
      def past
        @past ||= lessons.where("lessons.starts_at <= ?", @now)
                         .or(lessons.where(id: ::Student::History.past_lessons(theirs, @now).select(:id)))
                         .order(starts_at: :desc).limit(PAST_SHOWN)
      end

      # This year, from 1 Jan in Singapore: lessons booked for a day this year, and those the student
      # cancelled.
      def year_lessons
        year = @now.in_time_zone.all_year
        booked = theirs.where(starts_at: year)
                        .where("lessons.status IN ('confirmed', 'completed') OR (lessons.status = 'cancelled' AND " \
                               "lessons.id NOT IN (SELECT lesson_id FROM cancellations WHERE reason IN (?)))", NEVER_BOOKED)
        cancelled = booked.joins(:cancellation).where(cancellations: { reason: BY_STUDENT })
        [ cancelled.count, booked.count ]
      end

      # "3 of 20 lessons (15%)", or "No lessons booked this year".
      def cancellation_line
        cancelled, booked = year_lessons
        return "No lessons booked this year" if booked.zero?

        "#{cancelled} of #{booked} #{booked == 1 ? 'lesson' : 'lessons'} (#{(cancelled * 100.0 / booked).round}%)"
      end

      # Card charges for lessons, packages and months of a weekly class this year, less money their bank took back in a dispute
      # and what HiCoach sent back to the card. A refund that failed hasn't gone back, and one sent again later counts from
      # then: updated_at is when it last moved on (Payments::SendRefund). Money that came in and went back for a package payment that was
      # never a purchase is in neither (Packages::Buy.send_back), nor is money taken for a place in a class that only was to be held
      # (Payments::PlaceMoneyBack).
      def spent_cents
        range = @now.in_time_zone.beginning_of_year..@now
        # On the day the bank took it, also when its lesson ended in another year (M153).
        charges = CardPayment.where(payer: user, status: "charged", taken_early_at: nil, settled_at: range)
                             .or(CardPayment.where(payer: user, status: %w[held charged credited], taken_early_at: range)).sum(:charged_cents)
        packages = PackagePurchase.packages.where(payer: user, status: "paid", paid_at: range).sum(:charged_cents)
        # On the days "Payments" has them (Student::PaymentHistory): when the bank took the money, and when staff recorded a refund for its question.
        taken = CardDispute.left_joins(:card_payment, :package_purchase, :class_month)
                           .where("card_payments.payer_id = :id OR package_purchases.payer_id = :id OR class_months.payer_id = :id", id: user.id)
                           .reject { _1.nothing_bought? || _1.card_payment&.paid_for_nothing? }
                           .sum { |dispute| (range.cover?(dispute.refund_recorded_at || dispute.opened_at) ? dispute.refunded_cents : 0) +
                                            (dispute.money_taken? && range.cover?(dispute.taken_at || dispute.opened_at) ? dispute.amount_cents : 0) }
        months = ClassMonth.paid.where(payer: user, paid_at: range).sum(:amount_cents)
        back = CardRefund.where.not(status: %w[failed dropped]).left_joins(:card_payment, :class_month, :package_purchase).where(updated_at: range)
                         .where("card_payments.payer_id = :id OR class_months.payer_id = :id OR " \
                                "(package_purchases.payer_id = :id AND package_purchases.status = 'paid')", id: user.id)
                         .where("card_payments.status IS DISTINCT FROM 'returned'")
                         .sum(:amount_cents)
        # Given back at Airwallex by hand, from the day staff decided the disagreement about the lesson or class (Disagreements::Decide).
        paid = CardPayment.where(payer: user, status: "charged")
        by_hand = Disagreement.where(lesson_id: paid.select(:lesson_id)).or(Disagreement.where(group_class_place_id: paid.select(:group_class_place_id)))
                              .where(decided_at: range).sum(:by_hand_cents)
        charges + packages + months - taken - back - by_hand
      end

      # How a lesson was or will be paid: "S$80 charged", "1 h of credit, S$80 held", "S$80 owed", "Paid in the old app", or nil.
      def paid_line(lesson)
        parts = [ *Copy.old_app_paid(lesson) ]
        parts << "#{Copy.duration(lesson.reserved_credit_minutes)} of credit" if lesson.reserved_credit_minutes.positive? && !Credits::Settle.gone_back?(lesson)
        charged = CardPayment.taken(lesson)
        held = lesson.card_payments.find(&:held?) unless charged
        parts << "#{Copy.money(held.amount_cents)} held" if held
        parts << "#{Copy.money(charged.charged_cents)} charged" if charged
        refunds = [ *charged&.card_refunds, *lesson.disagreement&.card_refunds ]
        done, under_way = refunds.select(&:done?).sum(&:amount_cents), refunds.select(&:under_way?).sum(&:amount_cents)
        # And what somebody at HiCoach gave back at Airwallex: before staff decided a disagreement, or for a bank's enquiry.
        done += lesson.disagreement&.by_hand_cents.to_i + charged&.card_disputes.to_a.sum(&:refunded_cents)
        parts << "#{Copy.money(done)} given back" if done.positive?
        parts << "#{Copy.money(under_way)} being sent back" if under_way.positive?
        disputed = charged ? charged.card_disputes.select(&:money_taken?).sum(&:amount_cents) : 0
        parts << "#{Copy.money(disputed)} taken back by the bank" if disputed.positive?
        unpaid = lesson.unpaid_charge
        parts << "#{Copy.money(unpaid.amount_cents)} owed" if unpaid && !unpaid.paid?
        # "S$60 charged, 1 h of credit given back".
        given = lesson.credit_batches.sum(&:minutes)
        parts << "#{Copy.duration(given)} of credit given back" if given.positive?
        parts.join(", ").presence
      end

      private

      # Lessons they pay for, their children's included, and their own.
      # Their own learners are looked up first, as Family.lessons does: asked inside this query, PostgreSQL reads
      # everybody's lessons.
      def theirs = Lesson.where(payer: user).or(Lesson.where(learner_id: own_learners))
      def own_learners = @own_learners ||= user.learners.ids

      def lessons
        theirs.includes(:learner, :sport, :cancellation, :unpaid_charge, :credit_batches, disagreement: :card_refunds, card_payments: %i[card_refunds card_disputes], coach_profile: :user)
      end
    end
  end
end
