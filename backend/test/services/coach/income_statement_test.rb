require "test_helper"

module Coach
  # The yearly income statement (spec, "Yearly income statement"). Sat 12 Dec 2026, 8:45 am. Ben has
  # no earnings in the sample data.
  class IncomeStatementTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:new_coach)
    def statement(year = nil, at: now) = IncomeStatement.new(coach, year: year, now: at)

    def lesson(starts) = create_confirmed(learner: :marcus, starts_at: t(starts), ends_at: t(starts) + 1.hour, coach_profile: coach, status: "completed")

    def earn(cents, at, source: "lesson_charge", **attributes)
      CoachEarning.create!(coach_profile: coach, amount_cents: cents, source: source, earned_at: t(at), **attributes)
    end

    # An S$80 lesson paid by card: the student pays S$80 and the coach receives S$76.12.
    def paid_lesson(starts)
      made = lesson(starts)
      CardPayment.create!(lesson: made, payer: users(:marcus), payment_card: PaymentCard.find_by(user: users(:marcus)) || give_card(users(:marcus)),
                          status: "charged", amount_cents: 8_000, charged_cents: 8_000, intent_id: "int_#{SecureRandom.hex(4)}")
      earn(7_612, starts, lesson: made)
      made
    end

    def package(price, payout: "per_lesson", hours: 3)
      made = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: hours, price_cents: price)
      PackagePurchase.create!(package: made, coach_profile: coach, sport: sports(:tennis), payer: users(:marcus), hours: hours, price_cents: price,
                              expiry_weeks: 52, payout: payout, status: "paid", charged_cents: price, paid_at: t("2026-01-05 10:00"))
    end

    def amounts(month) = [ month.paid, month.fee, month.received ]

    test "each month's payments, fee and what the coach received, to this month" do
      paid_lesson("2026-03-02 17:00")
      paid_lesson("2026-03-09 17:00")
      paid_lesson("2026-12-01 17:00")
      months = statement.months
      assert_equal [ 12, "January", "December, so far" ], [ months.size, months.first.label, months.last.label ]
      assert_equal [ 16_000, 776, 15_224 ], amounts(months[2])
      assert_equal [ 0, 0, 0 ], amounts(months[3])
      assert_equal({ year: "2026", years: %w[2026], title: "Income statement 2026", paid: "S$240", fee: "-S$11.64", received: "S$228.36",
                     note: "Every month of 2026 so far, for your tax filing." }, statement.call)
    end

    test "an earlier year has all twelve months, and only years with earnings can be picked" do
      paid_lesson("2025-11-30 17:00")
      paid_lesson("2026-01-01 00:30")
      assert_equal %w[2026 2025], statement.years
      page = statement("2025")
      assert_equal [ 12, "December", 7_612, "Every month of 2025, for your tax filing." ],
                   [ page.months.size, page.months.last.label, page.received, page.call[:note] ]
      assert_equal [ 2026, 2026 ], [ statement("2019").year, statement("nonsense").year ]
    end

    test "a package's price is split as the coach receives it, and adds up to what the student paid" do
      purchase = package(10_000) # the coach receives S$94.40, S$31.46 for each hour and the last cents with the last
      [ [ 3_146, "2026-02-03 17:00" ], [ 3_146, "2026-02-10 17:00" ], [ 3_148, "2026-04-03 17:00" ] ].each do |cents, at|
        earn(cents, at, source: "package_credit_used", package_purchase: purchase)
      end
      months = statement.months
      assert_equal [ 6_665, 373, 6_292 ], amounts(months[1])
      assert_equal [ 3_335, 187, 3_148 ], amounts(months[3])
      assert_equal [ 10_000, 9_440 ], [ statement.paid, statement.received ]
    end

    test "a package paid upfront counts in full when it was bought" do
      earn(9_440, "2026-01-05 10:00", source: "package_upfront", package_purchase: package(10_000, payout: "upfront"))
      assert_equal [ 10_000, 560, 9_440 ], amounts(statement.months.first)
    end

    test "a lesson HiCoach covered, and money a student's bank took back" do
      covered = lesson("2026-05-04 17:00")
      UnpaidCharge.create!(lesson: covered, payer: users(:marcus), amount_cents: 8_000, reason: "declined", covered_at: now, covered_by: users(:daniel))
      earn(7_612, "2026-05-05 10:00", lesson: covered)
      earn(-8_000, "2026-06-05 10:00", source: "chargeback", lesson: covered)
      assert_equal [ 8_000, 388, 7_612 ], amounts(statement.months[4])
      assert_equal [ -8_000, 0, -8_000 ], amounts(statement.months[5])
    end

    test "a lesson HiCoach covered and then decided nobody pays leaves nothing on the year, and a card's refund leaves the fee" do
      covered = lesson("2026-05-04 17:00")
      UnpaidCharge.create!(lesson: covered, payer: users(:marcus), amount_cents: 8_000, reason: "declined", covered_at: now, covered_by: users(:daniel),
                           paid_at: now, paid_to: "nobody", marked_paid_by: users(:daniel))
      earn(7_612, "2026-05-05 10:00", lesson: covered)
      earn(-7_612, "2026-06-05 10:00", source: "refund", lesson: covered)
      assert_equal [ 8_000, 388, 7_612 ], amounts(statement.months[4])
      assert_equal [ -8_000, -388, -7_612 ], amounts(statement.months[5])
      assert_equal [ 0, 0, 0 ], amounts(statement)

      earn(-8_000, "2026-08-05 10:00", source: "refund", lesson: paid_lesson("2026-08-03 17:00"))
      assert_equal [ 0, 388, -388 ], amounts(statement.months[7])
    end

    test "the spreadsheet has a row for each month and the total" do
      paid_lesson("2026-12-01 17:00")
      rows = statement.to_csv.delete_prefix("\uFEFF").split("\r\n")
      assert_equal "Month,Students paid (S$),HiCoach's fee (S$),You received (S$)", rows.first
      assert_equal [ "January 2026,0.00,0.00,0.00", "December 2026 so far,80.00,3.88,76.12", "Total,80.00,3.88,76.12" ], rows.values_at(1, 12, 13)
    end

    test "the PDF is one page with the same amounts" do
      paid_lesson("2026-12-01 17:00")
      coach.user.update!(name: "José (Ben) Ong")
      pdf = IncomeStatementPdf.new(statement).render
      assert pdf.start_with?("%PDF-1.4"), "a PDF"
      [ "(Income statement 2026)", "(80.00)", "(76.12)", "(Jos\xE9 \\(Ben\\) Ong)".b, "(1 January 2026 to 12 December 2026. All" ].each { assert_includes pdf, _1.b }
      starts = pdf[/xref.*trailer/m].scan(/^(\d{10}) 00000 n/).flatten.map(&:to_i)
      assert_equal (1..7).map { "#{_1} 0 obj" }, starts.map { pdf.byteslice(_1, 7) }, "each object is where the list says"
    end

    test "several statements are one PDF with a page each" do
      pdf = IncomeStatementPdf.new(statement, statement).render
      assert_includes pdf, "/Kids [5 0 R 7 0 R] /Count 2"
      starts = pdf[/xref.*trailer/m].scan(/^(\d{10}) 00000 n/).flatten.map(&:to_i)
      assert_equal (1..9).map { "#{_1} 0 obj" }, starts.map { pdf.byteslice(_1, 7) }
    end

    # The words drawn under the heading, before the dates: [how far down, what].
    def named(name)
      coach.user.update!(name: name)
      IncomeStatementPdf.new(statement).render.scan(/56 (\d+) Td \((.*?)\) Tj/n).drop(1).take_while { _2 !~ /January/ }
    end

    test "the coach's name has its own line, two when it is long, and never runs off the page" do
      assert_equal [ [ "756", "Muhammad Firdaus bin Abdullah" ] ], named("Muhammad Firdaus bin Abdullah")
      long = "MUHAMMAD FIRDAUS BIN ABDULLAH RAHMAN S/O MOHAMED WAHAB BINTE WAN MOHAMMAD HAMDAN"
      assert_equal [ [ "756", "MUHAMMAD FIRDAUS BIN ABDULLAH RAHMAN S/O MOHAMED WAHAB BINTE" ], [ "740", "WAN MOHAMMAD HAMDAN" ] ], named(long)
    end

    test "a name in letters the PDF can't write has the coach's page address with what is left of it, or in its place" do
      coach.update!(slug: "li-ming")
      assert_equal [ [ "756", "Li Ming" ], [ "740", "hicoach.app/li-ming" ] ], named("李明 Li Ming")
      assert_equal [ [ "756", "hicoach.app/li-ming" ] ], named("陈伟")
      assert_equal [ [ "756", "Dang Van An" ] ], named("Đặng Văn An")
    end

    test "for the year a coach was moved from the old app it says what isn't included, on the screen and in the PDF" do
      assert_equal "Every month of 2026 so far, for your tax filing.", statement.call[:note]
      earn(7_612, "2027-01-05 17:00")
      V1Import.create!(v1_table: "coaches", v1_id: SecureRandom.uuid, v2_table: "coach_profiles", v2_id: coach.id, created_at: t("2026-11-10 01:00"))
      paid_lesson("2026-12-01 17:00")
      assert_equal "Every month of 2026 so far, for your tax filing. What you earned in the old app, before 10 November 2026, isn't included.",
                   statement.call[:note]
      assert_includes IncomeStatementPdf.new(statement).render, "What you earned in the old app, before 10 November 2026, isn't included."
      assert_equal "Every month of 2027 so far, for your tax filing.", statement(2027, at: t("2027-02-01 10:00")).call[:note]
    end

    test "every letter that is lined up on the right has a width" do
      words = IncomeStatementPdf::HEADINGS.join + "HiCoach"
      assert_empty words.chars.uniq - IncomeStatementPdf::WIDTHS.keys
    end
  end
end
