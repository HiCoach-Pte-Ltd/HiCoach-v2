module Import
  module V1
    # One statement for each coach of what they earned in v1, which doesn't move (Q14): a PDF with a page for each year,
    # as v2's own income statement (bin/rails v1:coach_statements). It reads v1's payment records, sends nothing and
    # writes nothing to v2.
    #
    # A line is a charge that went through and what v1 passed on to the coach from it. A lesson counts in the month it
    # was in and a package in the month it was bought, since v1 doesn't keep the day the money moved. What isn't counted:
    #
    #   refunded      the student got it back. v1 doesn't record whether the coach's part was taken back (findings,
    #                 section 5, money fault 6), so the statement says how many there were and each is printed for a check
    #   still_owed    the coach's part was never sent. The statement says how much
    #   unclear       anything else that doesn't add up, also when the charge, what was passed on and the booking don't name
    #                 the same coach. Every coach named gets no statement until somebody has looked
    class CoachStatements
      ROWS = <<~SQL.freeze
        SELECT p.id, p.transaction_type, p.status, p.amount, upper(trim(p.currency)) AS currency, p.parent_transaction_id AS parent_id, p.coach_id,
               coalesce(b.start_at, b.created_at) AS at, coalesce(b.is_refund, false) AS refunded, b.coach_id AS booking_coach_id
        FROM payment_transactions p LEFT JOIN bookings b ON p.payable_type = 'Booking' AND b.id = p.payable_id
        WHERE p.transaction_type IN ('captured', 'transferred_to_coach', 'refund') ORDER BY p.id
      SQL
      COACHES = <<~SQL.freeze
        SELECT c.id, u.id AS user_id, u.email, u.first_name, u.last_name, u.deleted_at FROM coaches c JOIN users u ON u.id = c.user_id
      SQL

      Payment = Data.define(:id, :kind, :at, :paid, :received)

      # A year of one coach, in the shape Coach::IncomeStatementPdf draws.
      Year = Data.define(:year, :coach_name, :coach_page, :to, :months, :notes) do
        def from = Date.new(year, 1, 1)
        def paid = months.sum(&:paid)
        def fee = months.sum(&:fee)
        def received = months.sum(&:received)
      end

      Statement = Data.define(:v1_id, :email, :name, :payments, :until_day) do
        def of(kind) = payments.select { _1.kind == kind }
        def unclear? = of(:unclear).any?

        def years
          counted = of(:counted).group_by { _1.at.to_date.year }
          return [] if counted.empty?

          # From the first year with anything to say, so that a refund before the first counted payment has its page.
          (payments.map { _1.at.to_date.year }.min..until_day.year).map do |year|
            to = [ Date.new(year, 12, 31), until_day ].min
            by_month = counted.fetch(year, []).group_by { _1.at.to_date.month }
            months = (1..to.month).map do |month|
              list = by_month.fetch(month, [])
              Coach::IncomeStatement::Month.new(label: Date::MONTHNAMES[month], paid: list.sum(&:paid), received: list.sum(&:received))
            end
            Year.new(year:, coach_name: name, coach_page: email, to:, months:, notes: notes(year))
          end
        end

        # A coach uses one page for one tax year, so it says only what was left out of that year.
        def notes(year)
          left_out = payments.select { _1.at.to_date.year == year }.group_by(&:kind)
          owed, back = left_out.fetch(:still_owed, []).sum(&:received), left_out.fetch(:refunded, []).size
          [ "Only money that came through the old HiCoach app is included.",
            "A lesson counts in its own month, and a package in the month it was bought.",
            ("Not included: #{Copy.money(owed)} that HiCoach still had to pay you on #{until_day.strftime('%-d %B %Y')}." if owed.positive?),
            ("Not included: #{back} #{'payment'.pluralize(back)} that went back to the student." if back.positive?) ].compact
        end

        # Two v1 logins can share an address in other capitals, so part of the coach's id is in the name too.
        def file = "#{email.tr('/\\', '_')} #{v1_id.first(8)}.pdf".strip

        def pdf = Coach::IncomeStatementPdf.new(*years).render
      end

      def self.call(folder: nil, test_accounts: People::TEST_ACCOUNTS) = Run.without_sql_log { new(test_accounts).call(folder) }

      def initialize(test_accounts = People::TEST_ACCOUNTS)
        @test_accounts = test_accounts
      end

      # The names of the files are the addresses they are for, so what is printed is counts and v1 ids only: a server keeps it in its log.
      def call(folder)
        ready, held = statements.partition { !_1.unclear? }
        all = ready + held
        ready, nothing = ready.partition { _1.years.any? }
        ready.each { File.binwrite(File.join(folder, _1.file), _1.pdf) } if folder
        totals = ready.flat_map(&:years)
        [ "Statements of what coaches earned in v1, to #{until_day.strftime('%-d %b %Y')}: #{ready.size}. #{folder ? 'Written to the folder. Nobody was sent one.' : 'Nothing was written.'}",
          "  students paid #{Copy.money(totals.sum(&:paid))}, HiCoach's fee #{Copy.money(totals.sum(&:fee))}, coaches received #{Copy.money(totals.sum(&:received))}",
          "coaches who closed their v1 account, so none is made: #{@closed}",
          "coaches whose payments are all still owed or given back, so none is made: #{nothing.size}",
          "still owed to coaches, not in the sums: #{Copy.money(all.flat_map { _1.of(:still_owed) }.sum(&:received))}",
          *listed("given back to the student, not in the sums. Look in Stripe whether the coach's part was taken back", all, :refunded),
          *listed("unclear, so these coaches have no statement yet: #{held.size}. Payments to look at in Stripe", all, :unclear),
          "payments of no coach v1 still has: #{@nobody}" ].join("\n")
      end

      # One for each login with money in v1, its coach rows put together.
      def statements
        @coaches = coaches = Source.rows(COACHES).index_by { _1["id"] }
        by_coach = payments.group_by { |coach_id, _| coaches[coach_id] }
        @nobody = by_coach.delete(nil).to_a.size
        people = by_coach.group_by { |coach, _| coach["user_id"] }.values.map { |rows| [ rows.first.first, rows.flat_map(&:last).map(&:last) ] }
        people.reject! { |coach, _| test_account?(coach) }
        closed, open = people.partition { |coach, _| coach["deleted_at"] }
        @closed = closed.size
        open.map do |coach, list|
          email = coach["email"].to_s.strip
          Statement.new(v1_id: coach["id"], email:, name: coach.values_at("first_name", "last_name").join(" ").squish.presence || email, payments: list, until_day:)
        end
      end

      private

      # [ v1 coach id, Payment ] for each charge that went through (once for every coach it names), and for each transfer that belongs to none.
      def payments
        rows = Source.rows(ROWS)
        charges = rows.select { _1["transaction_type"] == "captured" && _1["status"] == "succeeded" }
        children = rows.group_by { _1["parent_id"] }
        ids = charges.to_set { _1["id"] }
        strays = rows.select { _1["transaction_type"] == "transferred_to_coach" && !ids.include?(_1["parent_id"]) }
        charges.flat_map { |charge| of_each_coach(charge, children.fetch(charge["id"], [])) } +
          strays.map { [ _1["coach_id"], Payment.new(id: _1["id"], kind: :unclear, at: nil, paid: 0, received: 0) ] }
      end

      # Two coach rows of one login are one person.
      def of_each_coach(charge, children)
        named = [ charge["coach_id"], *children.pluck("coach_id"), charge["booking_coach_id"] ].compact.uniq { @coaches.dig(_1, "user_id") || _1 }
        payment = payment(charge, children)
        payment = payment.with(kind: :unclear) if named.many?
        named.map { [ _1, payment ] }
      end

      def payment(charge, children)
        sent, back = children.partition { _1["transaction_type"] == "transferred_to_coach" }
        paid, received = charge["amount"].to_i, sent.sum { _1["amount"].to_i }
        kind = if charge["at"].nil? then :unclear
        elsif back.any? || yes?(charge["refunded"]) then :refunded
        elsif sent.size != 1 || !received.between?(0, paid) || [ charge, *sent ].any? { _1["currency"] != "SGD" } then :unclear
        else { "succeeded" => :counted, "pending" => :still_owed }.fetch(sent.first["status"], :unclear)
        end
        # A late cancellation can be charged before the lesson's own day comes.
        Payment.new(id: charge["id"], kind:, at: charge["at"] && [ charge["at"].in_time_zone, newest ].min, paid:, received:)
      end

      def listed(what, all, kind)
        ids = all.flat_map { _1.of(kind) }.map(&:id).uniq
        [ "#{what}: #{ids.size}", *ids.map { "    v1 payment #{_1}" } ]
      end

      def test_account?(coach) = People.new(test_accounts: @test_accounts).test_account?(coach["email"].to_s.strip.downcase)
      def yes?(value) = [ true, "t" ].include?(value)
      def newest = @newest ||= Source.newest
      def until_day = newest.to_date
    end
  end
end
