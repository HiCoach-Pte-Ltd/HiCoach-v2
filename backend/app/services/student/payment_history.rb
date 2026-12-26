module Student
  # "Payments", hicoach.app/account/payments and the app's screen (docs/requirements.md, "Payments page"): what one
  # login paid and what came back, on the day the money moved, a year at a time, with a total for each month. It is
  # for matching a card statement, so it follows the day of the charge and not the lesson's, as History does.
  #
  # Every amount is read from the record of what was really taken or sent back, never worked out from a price. What
  # counts is what staff's "Spent" counts (Admin::Students), line by line, and what was paid outside the app. Only
  # the login's own payments: the other parent of a child sees theirs.
  # shortcut: reads all of the login's payments to show one year; read by year once a login has thousands.
  class PaymentHistory
    PATH = "/account/payments".freeze
    TITLE = "Payments".freeze
    HINT = "Each payment is on the day it was taken or sent back. Your bank can show it a few days later. " \
           "Money held for a coming lesson isn't here until it is taken.".freeze
    OLD_APP = "What you paid in the old app isn't here.".freeze
    NONE = "Each payment is listed here once it is taken.".freeze

    # way: :card, :paynow, :direct (paid outside the app), or nil for credit, which is no money.
    # lines: what it was for and how it was paid. who: the child, or the login's own first name.
    # package: for a package and not for a lesson or class, so for nobody by itself.
    Row = Data.define(:at, :title, :who, :lines, :cents, :way, :package) do
      def amount = Copy.signed_money(cents)
      def day = Copy.day(at)
    end

    Month = Data.define(:name, :rows) do
      def cents = rows.sum(&:cents)
      def total_line = "Total #{Copy.signed_money(cents)}"

      # "S$1,124.50 by card, S$85 paid directly": which part to look for on a card statement. nil when all of it is.
      def ways_line
        ways = rows.select(&:way).group_by(&:way)
        return if (ways.keys - [ :card ]).empty?

        WAYS.filter_map { |way, words| "#{Copy.signed_money(ways[way].sum(&:cents))} #{words}" if ways[way] }.join(", ")
      end

      # "Ella S$150, Max S$320, Packages S$360": for whom the money was, adding up to the total. nil unless it was for two
      # people or more. A package's credit can go to any of them.
      def names_line
        packages, named = rows.select(&:way).partition(&:package)
        sums = named.group_by(&:who).transform_values { _1.sum(&:cents) }
        # Someone whose name nobody has given yet (App::Words.who) can't be told apart.
        return if sums.size < 2 || sums.key?(nil)

        firsts = sums.keys.map { Copy.first_name(_1) }
        words = sums.sort.map { |name, cents| "#{firsts.one?(Copy.first_name(name)) ? Copy.first_name(name) : name}#{NBSP}#{Copy.signed_money(cents)}" }
        words << "#{PACKAGES}#{NBSP}#{Copy.signed_money(packages.sum(&:cents))}" if packages.any?
        words.join(", ")
      end
    end
    PACKAGES = "Packages".freeze
    # Keeps a name and its sum on one line.
    NBSP = "\u00A0".freeze
    WAYS = { card: "by card", paynow: "by PayNow", direct: "paid directly" }.freeze

    def initialize(user, year: nil)
      @user = user
      @asked = year.to_i
    end

    def payer_line = "Paid by #{@user.name}"

    # The years with something in them, newest first, and the one shown: the one asked for, else the newest.
    def years = @years ||= rows.map { _1.at.in_time_zone.year }.uniq
    def year = years.include?(@asked) ? @asked : years.first
    def other_years = years - [ year ]

    # Newest first, as History.
    def months
      @months ||= rows.select { _1.at.in_time_zone.year == year }.group_by { _1.at.in_time_zone.strftime("%B %Y") }
                      .map { |name, found| Month.new(name: name, rows: found) }
    end

    def none_line = (NONE if months.empty?)
    def old_app_line = (OLD_APP if Lesson.where(payer: @user, paid_in_old_app: true).exists?)

    private

    def rows = @rows ||= [ *card, *packages, *class_months, *direct, *credit_used, *credit_back, *credit_expired ].sort_by { [ _1.at, _1.title, _1.cents ] }.reverse

    # A lesson and a place in a class, with what their words read.
    LESSON = [ :sport, :learner, { coach_profile: :user } ].freeze
    SUBJECT = { lesson: [ *LESSON, :disagreement ], group_class_place: [ :learner, :disagreement, { group_class: [ :sport, :group_class_series, { coach_profile: :user } ] } ] }.freeze
    BACK = %i[card_refunds card_disputes].freeze

    # Money a card paid for a lesson or a class. Taken early, it left the card then and not at the lesson's end
    # (Payments::TakenEarly). Money that came in though nothing was owed is known by its LeftOverPayment (Payments::Sync).
    def card
      CardPayment.where(payer: @user).includes(:payment_card, :left_over_payment, *BACK, SUBJECT).flat_map do |payment|
        cents, at = taken(payment)
        next [] unless cents

        about = subject(payment.subject)
        how = payment.payment_card.label
        if payment.taken_before_it? then how += ", taken before the #{payment.noun}"
        elsif payment.status != "charged" && payment.left_over_payment.taken_day_unknown? then how += ", may have been taken on an earlier day"
        end
        [ row(at, about, [ about[:when], how ], cents, :card), *back(payment, about, :card), *by_hand(payment, about) ]
      end
    end

    # What somebody at HiCoach gave back at Airwallex, known since staff decided the disagreement
    # about the lesson or class (Disagreements::Decide).
    def by_hand(payment, about)
      decided = payment.subject&.disagreement if payment.status == "charged"
      return [] unless decided&.by_hand_cents&.positive?

      [ row(decided.decided_at, about, [ about[:when], "Sent back" ], -decided.by_hand_cents, :card, "Refund: ") ]
    end

    def taken(payment)
      return [ payment.charged_cents, payment.taken_early_at || payment.settled_at ] if payment.taken_early_at || payment.status == "charged"

      payment.left_over_payment&.then { [ _1.amount_cents, _1.taken_at || _1.created_at ] }
    end

    # A package's payment. One for a try that had failed is sent back whole, so both are here (Packages::Buy.send_back).
    # Credit from money taken early is no payment of its own, but what goes back for it is (PackagePurchase).
    def packages
      PackagePurchase.where(payer: @user).includes(:sport, :credit_batch, *BACK, coach_profile: :user).flat_map do |bought|
        next [] unless bought.taken_cents.positive? && (bought.paid? || bought.card_refunds.any?)

        about = { title: "#{bought.title} with #{coach(bought)}".upcase_first }
        way = bought.paynow? ? :paynow : :card
        at = bought.paid_at || bought.card_refunds.map(&:created_at).min
        how = [ (bought.paynow? ? "PayNow" : "Card"), ("not bought, so it goes back" unless bought.paid?) ].compact.join(", ")
        [ (row(at, about, [ how ], bought.taken_cents, way) if bought.package?), *back(bought, about, way) ].compact
      end
    end

    # A month of a weekly class, paid before 16 Dec 2026.
    def class_months
      ClassMonth.where(payer: @user).includes(:learner, *BACK, group_class_series: [ :sport, { coach_profile: :user } ]).flat_map do |month|
        next [] unless month.taken_cents.positive? && (month.paid? || month.card_refunds.any?)

        about = { title: "#{month.group_class_series.shown_title} with #{coach(month)}", who: App::Words.who(month.learner, @user) }
        at = month.paid_at || month.card_refunds.map(&:created_at).min
        [ row(at, about, [ "#{month.name}'s classes", "Card" ], month.taken_cents, :card), *back(month, about, :card) ]
      end
    end

    # What went back for one payment: sent by HiCoach, or taken by the login's bank. updated_at is when a refund last
    # moved on. One that failed hasn't gone back, and is here as no money.
    def back(paid, about, way)
      refunds = paid.card_refunds.filter_map do |refund|
        # What HiCoach refunded instead for the bank's enquiry has its own row.
        cents = refund.without_enquiry_cents
        next if cents.zero? || refund.bank_gave_all?

        said = if refund.settled_by_hand? then "#{Copy.money(cents)} was settled another way"
        elsif refund.failed? && refund.waits_for_bank? then "#{Copy.money(cents)} #{CardRefund.not_sent([ refund ])}"
        elsif refund.failed? then "#{Copy.money(cents)} couldn't be sent back"
        elsif refund.under_way? then "On its way back"
        else "Sent back"
        end
        row(refund.updated_at, about, [ about[:when], said ], refund.failed? ? 0 : -refund.amount_cents, way, "Refund: ")
      end
      disputes = paid.card_disputes.select(&:money_taken?).map do |dispute|
        # The day the bank took it: the dispute can have opened days before, with a question.
        row(dispute.taken_at || dispute.opened_at, about, [ about[:when], "Taken back by your bank" ], -dispute.amount_cents, way, "Refund: ")
      end
      # Refunded at Airwallex for an enquiry of the bank, once staff can record that (#1320 adds the two columns).
      asked = paid.card_disputes.select { _1.try(:refunded_cents).to_i.positive? }.map do |dispute|
        row(dispute.refund_recorded_at, about, [ about[:when], "Sent back" ], -dispute.refunded_cents, way, "Refund: ")
      end
      refunds + disputes + asked
    end

    # What was owed and paid outside the app, as staff marked it. Paid by card, it is the card's payment.
    def direct
      UnpaidCharge.where(payer: @user, paid_to: UnpaidCharge::PAID_TO).where.not(paid_at: nil)
                  .includes(SUBJECT, package_purchase: [ :sport, :credit_batch, { coach_profile: :user } ]).map do |owed|
        about = owed.for_package? ? { title: "#{owed.package_purchase.title} with #{coach(owed)}".upcase_first, when: "Credit used" } : subject(owed.subject)
        to = owed.paid_to == "coach" ? coach(owed) : "HiCoach"
        row(owed.paid_at, about, [ about[:when], "Paid directly to #{to}" ], owed.amount_cents, :direct)
      end
    end

    # A lesson credit paid for, or paid part of: S$0, with where the credit came from.
    def credit_used
      CreditUse.where(status: "used").joins(:credit_batch).where(credit_batches: { payer_id: @user.id })
               .includes(lesson: [ *LESSON, :cancellation ], credit_batch: { package_purchase: :sport }).map do |use|
        lesson = use.lesson
        # A renewed package can pay for a lesson that ended before (Packages::PayOwed).
        at = [ use.created_at, lesson.cancellation&.cancelled_at || lesson.ends_at ].max
        about = subject(lesson)
        row(at, about, [ about[:when], "#{Credits::Said.used(use.minutes)}, #{from(use.credit_batch, at)}" ], 0, nil)
      end
    end

    def from(batch, at)
      bought = batch.package_purchase
      return "from #{bought.title} bought on #{Copy.past_day(bought.paid_at, at)}" if batch.from_package?

      case batch.source
      when "moved" then "from the old app"
      when Payments::TakenEarly::SOURCE then "from money taken before a lesson"
      when "package" then "from a package"
      else "that you had been given back"
      end
    end

    # Credit given back for a lesson, in place of money.
    def credit_back
      CreditBatch.where(payer: @user).where.not(lesson_id: nil).includes(lesson: LESSON).map do |batch|
        about = subject(batch.lesson)
        row(batch.added_at, about, [ about[:when], Credits::Said.refunded(batch.minutes) ], 0, nil, "Refund: ")
      end
    end

    # Credit nobody booked by its last day: S$0, on that day, or it would be gone from Home without a word.
    def credit_expired
      gone = CreditBatch.where(payer: @user, expires_on: ...Date.current).not_used_up
                        .includes(:sport, :credit_uses, coach_profile: :user, package_purchase: :sport).to_a
      without_came_back(gone).filter_map do |batch, minutes|
        next unless minutes.positive?

        at = batch.expires_on.end_of_day
        row(at, { title: "#{batch.sport.name} credit with #{coach(batch)}" },
            [ "#{Credits::Said.expired(minutes)}, #{from(batch, at)}" ], 0, nil)
      end
    end

    # What is left of each, less the hours that came back after its last day because the coach cancelled their lesson
    # (Credits::KEPT_SOURCE): those are credit of their own, with a row and a last day of their own. Not by the lesson's own
    # use of the credit, which is gone once that lesson is on again.
    def without_came_back(gone)
      left = gone.index_with(&:left_minutes)
      CreditBatch.where(payer: @user, source: Credits::KEPT_SOURCE).order(:added_at).each do |kept|
        minutes = kept.minutes
        before = gone.select { _1.expires_on < Credits.today(kept.added_at) && same_credit(_1) == same_credit(kept) }
        before.sort_by(&:expires_on).reverse_each do |batch|
          taken = [ minutes, left[batch] ].min
          left[batch] -= taken
          minutes -= taken
        end
      end
      left
    end

    def same_credit(batch) = [ Packages::Kept.purchase_id(batch), batch.coach_profile_id, batch.sport_id ]

    def subject(subject)
      event = ForLessonOrClass.occasion(subject)
      lesson = subject.is_a?(Lesson)
      what = [ ("Cancelled" if subject.status == "cancelled"), lesson ? "lesson" : "class" ].compact.join(" ").upcase_first
      { title: lesson ? App::Words.lesson(event) : App::Words.group_class(event), who: App::Words.who(subject.learner, @user),
        when: "#{what} on #{Copy.day_time(event.starts_at)}" }
    end

    def coach(record) = App::Words.coach(record)

    def row(at, about, lines, cents, way, before = nil)
      Row.new(at: at, title: "#{before}#{about[:title]}", who: about[:who], lines: lines.compact, cents: cents, way: way,
              package: !about.key?(:who))
    end
  end
end
