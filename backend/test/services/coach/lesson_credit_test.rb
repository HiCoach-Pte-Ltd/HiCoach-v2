require "test_helper"

# What a lesson card says about the credit that pays for the lesson (spec, "Money on the lesson
# card"). Sarah Koh buys Daniel's package of 10 hours of tennis for S$955 on Tue 1 Dec 2026: after
# the fee it is worth S$915.12 to Daniel, S$91.51 an hour.
class CoachLessonCreditTest < ActiveSupport::TestCase
  def daniel = coach_profiles(:daniel)
  def sarah = users(:sarah_koh)
  def tennis = sports(:tennis)

  # charged_cents: 0 is a purchase on a site with payments off: the credit is given, nothing is paid.
  def buy(hours: 10, price_cents: 95_500, payout: "per_lesson", expiry_weeks: 52, payer: sarah, charged_cents: price_cents)
    package = Package.create!(coach_profile: daniel, sport: tennis, hours: hours, price_cents: price_cents, payout: payout,
                              expiry_weeks: expiry_weeks)
    purchase = PackagePurchase.create!(package: package, coach_profile: daniel, sport: tennis, payer: payer, hours: hours,
                                       price_cents: price_cents, expiry_weeks: expiry_weeks, payout: payout)
    travel_to t("2026-12-01 10:00")
    Packages::Buy.grant(purchase, charged_cents: charged_cents, now: Time.current)
  end

  # A lesson of Sarah's, booked on Wed 2 Dec.
  def book(from, minutes: 60, **attributes)
    travel_to t("2026-12-02 10:00")
    create_confirmed(learner: :sarah_koh, starts_at: t(from), ends_at: t(from) + minutes.minutes, **attributes)
  end

  def link(from, **attributes) = book(from, status: "waiting_for_student", created_via: "payment_link", **attributes)

  def finish(lesson)
    travel_to lesson.ends_at
    lesson.update!(status: "completed")
  end

  def cards(lessons)
    travel_to t("2026-12-12 08:45")
    found = Coach::LessonCredit.for(lessons, now: Time.current)
    lessons.map { found[_1.id] }
  end

  def card(lesson) = cards([ lesson ]).first

  NEXT = "A good time to offer Sarah the next package".freeze

  test "every lesson of a package says how far the package is, naming the smaller number" do
    buy
    lessons = (14..23).map { book("2026-12-#{_1} 10:00") }
    said = cards(lessons)

    assert_equal [ "First lesson of Sarah's 10-hour package",
                   "After this lesson: 2 of 10 hours done",
                   "After this lesson: 3 of 10 hours done",
                   "After this lesson: 4 of 10 hours done",
                   "Halfway through Sarah's package after this lesson",
                   "4 hours left after this lesson",
                   "3 hours left after this lesson",
                   "2 hours left after this lesson",
                   "1 hour left after this lesson",
                   "Last lesson of Sarah's 10-hour package" ], said.map { _1[:line] }
    assert_equal (1..10).map { _1 * 60 }, said.map { _1[:done_minutes] }
    assert_equal [ 600 ], said.map { _1[:total_minutes] }.uniq
  end

  test "a Paid per lesson package says what each lesson puts in the wallet; the last one carries the cents left over" do
    buy
    said = cards((14..23).map { book("2026-12-#{_1} 10:00") })

    assert_equal [ "S$91.51 to your wallet" ] * 9 + [ "S$91.53 to your wallet" ], said.map { _1[:wallet_line] }
    assert_equal 91_512, said.sum { _1[:wallet_cents] }
  end

  test "the student's bank took the unused hours: the last lesson booked says the cents left over too, as the wallet gets them" do
    purchase = buy
    lessons = (14..17).map { book("2026-12-#{_1} 10:00") }
    travel_to t("2026-12-03 10:00")
    CardDispute.create!(airwallex_id: "dst_1", package_purchase: purchase, amount_cents: 95_500, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE",
                        opened_at: Time.current)
    Packages::Chargeback.settle(purchase.reload, now: Time.current)
    assert_equal 360, purchase.credit_batch.reload.paid_back_minutes

    found = cards(lessons)
    # The rest of the package can't be booked, so the card has no bar, and says why.
    assert_equal [ [ "Paid with 1 h of credit. Sarah's bank took back the payment for the package.", nil, nil, nil, nil, nil ] ],
                 found.map { _1.values_at(:line, :done_minutes, :total_minutes, :part_line, :offer_line, :offer) }.uniq
    assert_equal "S$91.51 to your wallet", found.first[:wallet_line]
    said = found.map { _1[:wallet_cents] }
    assert_equal [ 9151, 9151, 9151, 9153 ], said
    lessons.each { finish(_1) }
    assert_equal said, lessons.map { |lesson| daniel.coach_earnings.where(lesson: lesson).sum(:amount_cents) }
  end

  test "the bank gave the payment back, or has only part of it: the card says how far the package is" do
    purchase = buy
    lesson = book("2026-12-14 10:00")
    dispute = CardDispute.create!(airwallex_id: "dst_1", package_purchase: purchase, amount_cents: 40_000, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE",
                                  opened_at: Time.current)
    assert_equal [ "First lesson of Sarah's 10-hour package", 60, 600 ], card(lesson).values_at(:line, :done_minutes, :total_minutes)

    dispute.update!(amount_cents: 95_500)
    assert_nil card(lesson)[:done_minutes]
    dispute.update!(status: "WON")
    assert_equal [ "First lesson of Sarah's 10-hour package", 60, 600 ], card(lesson).values_at(:line, :done_minutes, :total_minutes)
  end

  test "with 2 hours or less left the card says it is a good time to offer the next package, and to whom" do
    buy
    said = cards((14..23).map { book("2026-12-#{_1} 10:00") })

    assert_equal [ nil ] * 7 + [ NEXT ] * 3, said.map { _1[:offer_line] }
    to_sarah = { learner_id: learners(:sarah_koh).id, payer_id: sarah.id }
    assert_equal [ nil ] * 7 + [ to_sarah ] * 3, said.map { _1[:offer] }
  end

  test "with 2 hours and a quarter left it isn't the time to offer the next package yet" do
    buy
    said = cards((14..20).map { book("2026-12-#{_1} 10:00") } + [ book("2026-12-21 10:00", minutes: 45) ])

    assert_equal [ "2 h 15 min left after this lesson", nil, nil ], said.last.values_at(:line, :offer_line, :offer)
  end

  test "a student who already has the next package isn't offered another" do
    buy
    buy(expiry_weeks: 60)
    said = cards((14..23).map { book("2026-12-#{_1} 10:00") })

    assert_equal [ nil ], said.map { _1[:offer_line] }.uniq
    assert_equal [ nil ], said.map { _1[:offer] }.uniq
    assert_equal "Last lesson of Sarah's 10-hour package", said.last[:line]
  end

  # Seen in a browser, 23 Dec 2026: "A good time to offer Mei the next package", which Mei's was about to buy by itself.
  test "a student whose package renews by itself isn't offered the next one, and is once that is off" do
    buy
    lessons = (14..23).map { book("2026-12-#{_1} 10:00") }
    purchase = PackagePurchase.find_by!(payer: sarah)
    give_card(sarah)
    with_payments do
      purchase.update!(auto_renew: true)
      assert_equal [ [ nil, nil ] ], cards(lessons).map { _1.values_at(:offer_line, :offer) }.uniq
      assert_equal "Last lesson of Sarah's 10-hour package", card(lessons.last)[:line]

      purchase.update!(auto_renew: false)
      assert_equal NEXT, card(lessons.last)[:offer_line]

      purchase.update!(auto_renew: true)
      purchase.package.update!(status: "paused")
      assert_equal NEXT, card(lessons.last)[:offer_line], "a paused package doesn't renew"
    end
  end

  test "the lesson that finishes a coach's first package says it unlocks Paid upfront, until they can offer it" do
    buy(hours: 2, price_cents: 20_000)
    first, last = book("2026-12-14 10:00"), book("2026-12-15 10:00")

    assert_equal [ nil, "Finishing this package unlocks Paid upfront" ], cards([ first, last ]).map { _1[:unlock_line] }
    assert_equal [ "First lesson of Sarah's 2-hour package", "Last lesson of Sarah's 2-hour package" ], cards([ first, last ]).map { _1[:line] }

    daniel.update!(verified_at: Time.current)
    assert_nil card(last)[:unlock_line]
  end

  test "lessons already taught count as done, and the lessons left keep their lines and amounts" do
    buy
    lessons = (14..23).map { book("2026-12-#{_1} 10:00") }
    lessons.first(3).each { finish(_1) }
    travel_to t("2026-12-16 12:00")
    left = lessons.drop(3)
    found = Coach::LessonCredit.for(lessons, now: Time.current)

    assert_equal left.map(&:id), found.keys, "a lesson that is over has no line"
    assert_equal "After this lesson: 4 of 10 hours done", found[left.first.id][:line]
    assert_equal [ "Last lesson of Sarah's 10-hour package", "S$91.53 to your wallet" ], found[left.last.id].values_at(:line, :wallet_line)
  end

  test "lessons of other lengths: hours and minutes, and the card pays what the package can't" do
    buy
    lessons = (14..20).map { book("2026-12-#{_1} 10:00", minutes: 90) }
    said = cards(lessons)

    assert_equal [ "First lesson of Sarah's 10-hour package",
                   "After this lesson: 3 of 10 hours done",
                   "After this lesson: 4 h 30 min of 10 hours done",
                   "4 hours left after this lesson",
                   "2 h 30 min left after this lesson",
                   "1 hour left after this lesson",
                   "Last lesson of Sarah's 10-hour package" ], said.map { _1[:line] }
    # S$91.51 an hour is S$137.26 for 90 minutes; the last hour carries what the rounding left.
    assert_equal [ 13_726 ] * 6 + [ 9_156 ], said.map { _1[:wallet_cents] }
    assert_equal 91_512, said.sum { _1[:wallet_cents] }
    # The seventh lesson has an hour of credit; its last half hour is on Sarah's card.
    assert_equal "You earn S$37.56", Coach::LessonMoney.for(lessons.last.reload)[:line]
    assert_equal [ nil ] * 6 + [ "Paid with 1 h of credit, then by card" ], said.map { _1[:part_line] }
  end

  test "a Paid upfront package says so: nothing more comes for its lessons" do
    buy(payout: "upfront")
    said = card(book("2026-12-14 10:00"))

    assert_equal [ "First lesson of Sarah's 10-hour package", "Paid upfront", 0 ], said.values_at(:line, :wallet_line, :wallet_cents)
  end

  test "a lesson that finishes one package and starts the next shows the one it finishes" do
    buy(hours: 2, price_cents: 20_000)
    buy(expiry_weeks: 60)
    first = book("2026-12-14 10:00", minutes: 90)
    second = book("2026-12-15 10:00", minutes: 90)

    said = card(second)
    assert_equal [ "Last lesson of Sarah's 2-hour package", 120, 120 ], said.values_at(:line, :done_minutes, :total_minutes)
    assert_nil said[:offer_line], "the next package is bought already"
    assert_equal "First lesson of Sarah's 2-hour package", card(first)[:line]
  end

  test "the package is named after whoever paid for it; one bought with payments off has no amount" do
    buy(payer: users(:lisa), charged_cents: 0)
    travel_to t("2026-12-02 10:00")
    chloe = lessons(:chloe_today)
    chloe.update_columns(reserved_credit_minutes: 0)
    Credits::Settle.new(chloe, now: Time.current).call

    said = card(chloe.reload)
    assert_equal "First lesson of Lisa's 10-hour package", said[:line]
    assert_equal [ 0, nil ], said.values_at(:wallet_cents, :wallet_line), "nothing was paid, so nothing comes"
  end

  test "credit with no purchase behind it, like the sample data's, reads as credit from no package" do
    travel_to t("2026-12-02 10:00")
    give_credit(sarah, 600)
    assert_equal "Paid with 1 h of credit", card(book("2026-12-14 10:00"))[:line]
  end

  test "credit from no package that covers part of the lesson, or all but the distance charge, says what a card pays" do
    part = book("2026-12-14 10:00")
    part.update!(reserved_credit_minutes: 30)
    assert_equal [ "Paid with 30 min of credit, then by card", nil ], card(part).values_at(:line, :part_line)
    part.update!(reserved_credit_minutes: 60, surcharge_cents: 3000, surcharge_km: 5)
    assert_equal "Paid with 1 h of credit, and the distance charge by card", card(part)[:line]
  end

  test "credit that came from no package has no bar" do
    travel_to t("2026-12-02 10:00")
    give_credit(sarah, 60, source: "weather")
    said = card(book("2026-12-14 10:00"))

    assert_equal({ line: "Paid with 1 h of credit", done_minutes: nil, total_minutes: nil, part_line: nil, wallet_cents: 0, wallet_line: nil,
                   offer_line: nil, unlock_line: nil, offer: nil }, said)
    # Credit written straight onto a lesson, as the sample lessons have it, reads the same.
    assert_equal "Paid with 1 h of credit", card(lessons(:chloe_today))[:line]
  end

  test "a lesson the card pays for in full has no credit line" do
    assert_nil card(lessons(:marcus_today))
  end

  test "a lesson link says the credit it would use, as the student's own page does, and names only the card's part" do
    buy
    link = link("2026-12-14 10:00", minutes: 90)
    assert_equal 0, link.reserved_credit_minutes
    said = Coach::LessonCard.call(link, money: true)
    assert_equal [ "Uses 1 h 30 min of credit once Sarah confirms", nil, nil ],
                 [ said.dig(:credit, :line), said.dig(:credit, :wallet_line), said[:money] ]
    assert_equal [ 90, 0, "1 h 30 min of credit once Sarah confirms" ],
                 Coach::LessonDetails.new(daniel, link, now: Time.current).call[:payment].values_at(:credit_minutes, :card_cents, :line)

    CreditBatch.where(payer: sarah).update_all(minutes: 60)
    said = Coach::LessonCard.call(link, money: true)
    assert_equal [ "Uses 1 h of credit once Sarah confirms", 4000 ], [ said.dig(:credit, :line), said.dig(:money, :card_cents) ]
    [ false, true ].each do |on|
      Payments.stub(:on?, on) do
        assert_equal "1 h of credit once Sarah confirms, S$40 on Sarah's card",
                     Coach::LessonDetails.new(daniel, link, now: Time.current).call.dig(:payment, :line)
      end
    end
  end

  test "a lesson link for someone with no credit, or for nobody yet, has only its card line" do
    link = link("2026-12-14 10:00")
    assert_nil card(link)
    assert_equal "S$80 on Sarah's card", Coach::LessonDetails.new(daniel, link, now: Time.current).call.dig(:payment, :line)

    buy
    link.update!(payer: nil)
    assert_nil card(link)
    assert_equal 8000, Coach::LessonMoney.for(link)[:card_cents]
  end

  test "it is on Home, Schedule and Requests, and not on the lesson's own screen" do
    buy
    lesson = book("2026-12-12 15:00")
    travel_to t("2026-12-12 08:45")

    home = Coach::HomeSummary.new(daniel, now: Time.current).call
    mine = home.dig(:today, :lessons).find { _1[:id] == lesson.id }
    assert_equal "First lesson of Sarah's 10-hour package", mine.dig(:credit, :line)
    assert_nil mine[:money], "the package pays for all of it"

    assert_equal "First lesson of Sarah's 10-hour package", Coach::LessonCard.call(lesson, money: true).dig(:credit, :line)
    assert_nil Coach::LessonCard.call(lesson)[:credit]
    assert_nil Coach::LessonDetails.new(daniel, lesson, now: Time.current).call.dig(:lesson, :credit)
  end

  test "Home's expected money counts a booked lesson's credit at what it will put in the wallet" do
    travel_to t("2026-12-12 08:45")
    before = Coach::HomeSummary.new(daniel, now: Time.current).call.dig(:month, :booked_cents)

    buy
    book("2026-12-20 15:00")
    travel_to t("2026-12-12 08:45")
    assert_equal before + 9_151, Coach::HomeSummary.new(daniel, now: Time.current).call.dig(:month, :booked_cents)
  end

  test "Home's expected money counts nothing more for credit that was paid upfront" do
    travel_to t("2026-12-12 08:45")
    before = Coach::HomeSummary.new(daniel, now: Time.current).call.dig(:month, :booked_cents)

    buy(payout: "upfront")
    book("2026-12-20 15:00")
    travel_to t("2026-12-12 08:45")
    assert_equal before, Coach::HomeSummary.new(daniel, now: Time.current).call.dig(:month, :booked_cents)
  end
end
