require "test_helper"

# What a lesson card says about the credit that pays for the lesson (spec, "Money on the lesson
# card"). Sarah Koh buys Daniel's package of 10 hours of tennis for S$955 on Tue 1 Dec 2026: after
# the fee it is worth S$921.53 to Daniel, S$92.15 an hour.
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
  def book(from, minutes: 60)
    travel_to t("2026-12-02 10:00")
    create_confirmed(learner: :sarah_koh, starts_at: t(from), ends_at: t(from) + minutes.minutes)
  end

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

    assert_equal [ "S$92.15 to your wallet" ] * 9 + [ "S$92.18 to your wallet" ], said.map { _1[:wallet_line] }
    assert_equal 92_153, said.sum { _1[:wallet_cents] }
  end

  test "with 2 hours or less left the card says it is a good time to offer the next package, and to whom" do
    buy
    said = cards((14..23).map { book("2026-12-#{_1} 10:00") })

    assert_equal [ nil ] * 7 + [ NEXT ] * 3, said.map { _1[:offer_line] }
    to_sarah = { learner_id: learners(:sarah_koh).id, payer_id: sarah.id }
    assert_equal [ nil ] * 7 + [ to_sarah ] * 3, said.map { _1[:offer] }
  end

  test "a student who already has the next package isn't offered another" do
    buy
    buy(expiry_weeks: 60)
    said = cards((14..23).map { book("2026-12-#{_1} 10:00") })

    assert_equal [ nil ], said.map { _1[:offer_line] }.uniq
    assert_equal [ nil ], said.map { _1[:offer] }.uniq
    assert_equal "Last lesson of Sarah's 10-hour package", said.last[:line]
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
    assert_equal [ "Last lesson of Sarah's 10-hour package", "S$92.18 to your wallet" ], found[left.last.id].values_at(:line, :wallet_line)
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
    # S$92.15 an hour is S$138.22 for 90 minutes; the last hour carries what the rounding left.
    assert_equal [ 13_822 ] * 6 + [ 9_221 ], said.map { _1[:wallet_cents] }
    assert_equal 92_153, said.sum { _1[:wallet_cents] }
    # The seventh lesson has an hour of credit; its last half hour is on Sarah's card.
    assert_equal "S$40 on Sarah's card · you receive S$37.64", Coach::LessonMoney.for(lessons.last.reload)[:line]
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

  test "credit that came from no package has no bar" do
    travel_to t("2026-12-02 10:00")
    give_credit(sarah, 60, source: "weather")
    said = card(book("2026-12-14 10:00"))

    assert_equal({ line: "Paid with 1 h of credit", done_minutes: nil, total_minutes: nil, wallet_cents: 0, wallet_line: nil,
                   offer_line: nil, unlock_line: nil, offer: nil }, said)
    # Credit written straight onto a lesson, as the sample lessons have it, reads the same.
    assert_equal "Paid with 1 h of credit", card(lessons(:chloe_today))[:line]
  end

  test "a lesson the card pays for in full has no credit line" do
    assert_nil card(lessons(:marcus_today))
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
    assert_equal before + 9_215, Coach::HomeSummary.new(daniel, now: Time.current).call.dig(:month, :booked_cents)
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
