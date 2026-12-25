module Coach
  # A calendar year's money for the coach's tax filing (spec, "Yearly income statement"): for each
  # month what students paid, HiCoach's fee and what the coach received (CoachEarning::COUNTS_AT says
  # which month). What was received is the wallet's own entries (CoachEarning), so it always agrees
  # with "Earnings". A chargeback takes the student's money off again, with no fee.
  class IncomeStatement
    Month = Data.define(:label, :paid, :received) do
      def fee = paid - received
    end
    NOTE = "Only money that came through HiCoach is included.".freeze

    attr_reader :year

    def initialize(coach_profile, year: nil, now: Time.current)
      @coach = coach_profile
      @today = now.in_time_zone.to_date
      @year = years.include?(year.to_s) ? year.to_i : @today.year
    end

    # The years that can be picked, the newest first.
    def years
      @years ||= begin
        first = @coach.coach_earnings.first_counted_on&.year || @today.year
        @today.year.downto(first).map(&:to_s)
      end
    end

    def call
      { year: @year.to_s, years: years, title: "Income statement #{@year}", paid: Copy.signed_money(paid), fee: Copy.signed_money(-fee),
        received: Copy.signed_money(received), note: [ "Every month of #{@year}#{' so far' if so_far?}, for your tax filing.", old_app_note ].compact.join(" ") }
    end

    # For the year a coach was moved from the old app; nil otherwise.
    def old_app_note
      moved_on = @coach.moved_on
      "What you earned in the old app, before #{moved_on.strftime('%-d %B %Y')}, isn't included." if moved_on&.year == @year
    end

    def notes = [ NOTE, old_app_note ].compact
    def coach_name = @coach.user.name
    def coach_page = WebAddress.shown(@coach.booking_page_url)
    def from = Date.new(@year, 1, 1)
    def to = so_far? ? @today : Date.new(@year, 12, 31)
    def paid = months.sum(&:paid)
    def fee = months.sum(&:fee)
    def received = months.sum(&:received)

    # January to December, or to this month in a year that isn't over.
    def months
      @months ||= (1..to.month).map do |number|
        list = by_month.fetch(number, [])
        label = Date.new(@year, number, 1).strftime("%B")
        Month.new(label: so_far? && number == to.month ? "#{label}, so far" : label, paid: list.sum { paid_for(_1) }, received: list.sum(&:amount_cents))
      end
    end

    # ponytail: month names and amounts need no quoting, so the rows are joined by hand.
    # The file opened in Excel, Numbers or Google Sheets. It starts with a mark that tells Excel the text is UTF-8.
    def to_csv
      rows = [ [ "Month", "Students paid (S$)", "HiCoach's fee (S$)", "You received (S$)" ] ]
      rows += months.map { [ _1.label.sub(/\A\w+/) { |month| "#{month} #{@year}" }.delete(","), *amounts(_1.paid, _1.fee, _1.received) ] }
      rows << [ "Total", *amounts(paid, fee, received) ]
      "\uFEFF#{rows.map { _1.join(',') }.join("\r\n")}\r\n"
    end

    private

    def so_far? = @year == @today.year
    def amounts(*cents) = cents.map { format("%.2f", _1 / 100.0) }

    def by_month
      times = from.in_time_zone...Date.new(@year + 1, 1, 1).in_time_zone
      @by_month ||= @coach.coach_earnings.counted_in(times).select("coach_earnings.*, #{CoachEarning::COUNTS_AT} AS counts_at").includes(:package_purchase, lesson: [ :unpaid_charge, { card_payments: %i[left_over_payment card_refunds] } ], group_class_place: [ :unpaid_charge, :disagreement, :month_share, { card_payments: [ :left_over_payment, { card_refunds: :left_over_payment } ] } ])
                          .group_by { _1.counts_at.in_time_zone.month }
    end

    # What the student paid for one entry of the wallet.
    def paid_for(earning)
      case earning.source
      when "lesson_charge", "cancellation_charge", "class_charge"
        lesson = earning.subject
        counted_when_covered(lesson) || covered_cents(lesson) || by_card(lesson&.card_payments&.find { _1.status == "charged" }) || lesson&.unpaid_charge&.amount_cents || earning.amount_cents
      when "class_month" then earning.group_class_place&.month_share&.cents || earning.amount_cents
      when "package_upfront", "package_credit_used", "package_credit_expired" then package_shares.fetch(earning.id, earning.amount_cents)
      when "refund" then (never_paid_cents(earning.subject) unless earning.package_purchase_id) || earning.amount_cents
      else earning.amount_cents
      end
    end

    # HiCoach paid the coach for all that the student owed, so that is what counts, however much of it the student pays since.
    def covered_cents(lesson)
      owed = lesson&.unpaid_charge
      owed.amount_cents if owed&.covered?
    end

    # What a class didn't cost of money taken early isn't what the student paid: it goes back to them, whenever that is.
    def by_card(payment)
      payment && payment.earned_from_cents - payment.card_refunds.select(&:over_class_cost?).sum(&:amount_cents)
    end

    # HiCoach paid the coach for a lesson or class the student owed, then decided that nobody pays
    # (Disagreements::GiveBack): what was counted as paid goes off again, not only the coach's part of it. What a package
    # paid for is a row of its own.
    def never_paid_cents(lesson)
      owed = lesson&.unpaid_charge
      return -owed.amount_cents if owed&.paid_to == UnpaidCharge::NOBODY

      -lesson.let_go_cents if lesson.is_a?(Lesson) && lesson.let_go_cents.positive?
    end

    # The same when only part was let go: all of it was counted when HiCoach paid the coach, and the part goes off.
    # Paid only after the decision, it was never more than what stayed owed.
    def counted_when_covered(lesson)
      return unless lesson.is_a?(Lesson) && lesson.let_go_cents.positive? && lesson.unpaid_charge&.covered?
      return if lesson.unpaid_charge.covered_at >= lesson.disagreement.decided_at

      lesson.unpaid_charge.amount_cents + lesson.let_go_cents
    end

    # { earning id => cents }: each payment out of a package's price, in step with what the coach has
    # received of it, so the parts add up to exactly what the student paid.
    def package_shares
      @package_shares ||= begin
        purchases = by_month.values.flatten.filter_map(&:package_purchase).uniq
        entries = CoachEarning.where(package_purchase: purchases).where.not(source: "promo_code").order(:earned_at, :created_at, :id).group_by(&:package_purchase_id)
        purchases.each_with_object({}) { |purchase, shares| share_out(purchase, entries.fetch(purchase.id, []), shares) }
      end
    end

    def share_out(purchase, entries, shares)
      return unless purchase.coach_cents.positive?

      so_far = 0
      price = ->(received) { (Rational(received * purchase.charged_cents, purchase.coach_cents)).round }
      entries.each do |entry|
        shares[entry.id] = price[so_far + entry.amount_cents] - price[so_far]
        so_far += entry.amount_cents
      end
    end
  end
end
