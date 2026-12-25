require "test_helper"

# A weekly lesson booked in time with credit that has passed its last day since. A holiday cancels it, and the lesson
# comes back when the holiday is removed: it keeps the credit it had, so nobody pays for it a second time.
class CreditsBookedAgainTest < ActiveSupport::TestCase
  setup do
    @fake = Payments::Fake.new
    Payments.gateway = @fake
    # 3 hours for S$240: the fee is S$8.64 + S$0.50 + S$1.50, so S$229.36 is the coach's, S$76.45 an hour and 1 cent over.
    travel_to t("2026-11-02 10:00")
    package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 3, price_cents: 24_000, payout: "per_lesson", expiry_weeks: 4)
    run = Packages::Buy.new(PackageLink.create!(coach_profile: daniel, package: package), lisa, now: Time.current)
    intent_id = run.start[:intent_id]
    @fake.approve(intent_id)
    give_card(lisa)
    @purchase = run.finish(intent_id) && PackagePurchase.find_by!(intent_id: intent_id)
    @lesson = lessons(:chloe_today).recurring_series.lessons.where("starts_at > ?", t("2026-12-14 00:00")).order(:starts_at).first
    @purchase.credit_batch.credit_uses.create!(lesson: @lesson, minutes: 60, status: "reserved")
    @lesson.update!(reserved_credit_minutes: 60)
    travel_to t("2026-12-12 08:45")
  end
  teardown { Payments.gateway = nil }

  def daniel = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def day = @lesson.starts_at.in_time_zone.to_date
  def card(lesson = Lesson.find(@lesson.id)) = Lessons::Payment.new(lesson, now: Time.current).card_cents
  def earned = CoachEarning.where(package_purchase: @purchase).order(:earned_at, :source).pluck(:source, :amount_cents)

  def holiday = Holidays::Set.new(daniel, starts_on: day, ends_on: day, now: Time.current).call
  def holiday_off = Holidays::Change.new(CoachHoliday.find_by!(coach_profile: daniel, starts_on: day), now: Time.current).call

  # Everything that runs by itself, twice, up to the lesson's end.
  def ends
    [ @lesson.starts_at - 6.days, @lesson.starts_at - 1.day, @lesson.ends_at + 1.minute ].each do |time|
      travel_to [ time, Time.current ].max
      2.times { [ CardHoldsJob, CardChargesJob, PackageCreditsJob ].each(&:perform_now) }
    end
  end

  test "a holiday set and removed: the card isn't charged and the coach is paid once" do
    assert_equal 0, card
    holiday
    assert_equal "cancelled", @lesson.reload.status
    travel 1.hour
    holiday_off
    assert_equal [ "confirmed", 60, 0 ], [ @lesson.reload.status, @lesson.reserved_credit_minutes, card ]
    ends
    assert_equal "completed", @lesson.reload.status
    assert_empty CardPayment.where(lesson: @lesson)
    assert_equal [ [ "package_credit_expired", 15_290 ], [ "package_credit_used", 7_646 ] ], earned.sort
  end

  test "the same when the coach was paid for the hour as expired in between: not a second time" do
    holiday
    PackageCreditsJob.perform_now
    assert_equal 22_936, earned.sum(&:last)
    travel 1.hour
    holiday_off
    assert_equal 0, card
    ends
    assert_equal [ [ "package_credit_expired", 22_936 ] ], earned
    assert_empty CardPayment.where(lesson: @lesson)
  end

  test "in between, with another booked hour of the package: each hour is paid for once" do
    other = create_confirmed(learner: :chloe, starts_at: t("2026-12-28 13:00"), ends_at: t("2026-12-28 14:00"), payer: lisa)
    CreditUse.where(lesson: other).destroy_all
    @purchase.credit_batch.credit_uses.create!(lesson: other, minutes: 60, status: "reserved")
    other.update_columns(reserved_credit_minutes: 60)
    holiday
    PackageCreditsJob.perform_now
    assert_equal 15_290, earned.sum(&:last)
    travel 1.hour
    holiday_off
    ends
    assert_equal 15_290, earned.sum(&:last)
    travel_to other.ends_at + 1.minute
    2.times { [ CardChargesJob, PackageCreditsJob ].each(&:perform_now) }
    assert_equal 22_936, earned.sum(&:last)
    assert_empty CardPayment.where(lesson: [ @lesson, other ])
  end

  test "the student's own holiday, removed: the same" do
    StudentHolidays::Set.new(lisa, learners: [ learners(:chloe) ], starts_on: day, ends_on: day, now: Time.current).call
    assert_equal "cancelled", @lesson.reload.status
    StudentHolidays::Change.new(StudentHoliday.find_by!(learner: learners(:chloe), starts_on: day), by: lisa, now: Time.current).call
    assert_equal [ "confirmed", 60, 0 ], [ @lesson.reload.status, @lesson.reserved_credit_minutes, card ]
  end

  def batch = @purchase.credit_batch.reload
  def off_line = Notification.where(user: lisa, kind: "coach_holiday_removed").order(:created_at).last.body
  def jobs = 2.times { [ CardHoldsJob, CardChargesJob, PackageCreditsJob ].each(&:perform_now) }
  def coach_line = Coach::LessonCard.call(Lesson.find(@lesson.id), money: true).dig(:credit, :wallet_line)
  def owed = UnpaidCharge.owing.find_by(package_purchase: @purchase)&.amount_cents

  def dispute(stage = "CHARGEBACK", status = "REQUIRES_RESPONSE")
    @fake.dispute_becomes("dst_1", intent_id: @purchase.intent_id, stage: stage, status: status, amount_cents: 24_000)
    Payments::Chargeback.new("dst_1", now: Time.current).call
  end

  # The hour's credit had its last day on 30 Nov.
  test "what both read: the credit pays for it, and the coach was paid already" do
    assert_equal "S$76.45 to your wallet", coach_line
    holiday
    PackageCreditsJob.perform_now
    travel 1.hour
    holiday_off
    assert_equal "Daniel removed the holiday from Sat 19 Dec. Chloe's lesson on Sat 19 Dec is back on. Your 1 h of credit pays for it.", off_line
    assert_equal "Paid to your wallet on Sat 12 Dec", coach_line
  end

  test "the next lesson of the package says its own full sum, not what is left after the one paid already" do
    later = @lesson.recurring_series.lessons.where("starts_at > ?", @lesson.starts_at).order(:starts_at).first
    batch.credit_uses.create!(lesson: later, minutes: 60, status: "reserved")
    later.update_columns(reserved_credit_minutes: 60)
    holiday
    jobs
    assert_equal 15_290, earned.sum(&:last)
    travel 1.hour
    holiday_off
    said = [ @lesson, later ].map { Coach::LessonCard.call(Lesson.find(_1.id), money: true).dig(:credit, :wallet_line) }
    assert_equal [ "Paid to your wallet on Sat 12 Dec", "S$76.46 to your wallet" ], said
  end

  test "the expired hour already sent to the coach's bank: paid once, and nothing comes off the wallet" do
    holiday
    jobs
    before = Coach::Wallet.available_cents(daniel, Time.current)
    Withdrawal.create!(coach_profile: daniel, amount_cents: before, requested_at: Time.current, paid_on: Date.current, status: "paid")
    assert_equal 0, Coach::Wallet.available_cents(daniel, Time.current)
    travel 1.hour
    holiday_off
    ends
    assert_equal 22_936, earned.sum(&:last)
    assert_operator Coach::Wallet.available_cents(daniel, Time.current), :>=, 0
    assert_empty CardPayment.where(lesson: @lesson)
  end

  test "expired only between setting the holiday and taking it off: the same" do
    batch.update!(expires_on: Date.new(2026, 12, 12))
    holiday
    jobs
    assert_empty earned
    travel_to t("2026-12-13 09:00")
    jobs
    assert_equal 22_936, earned.sum(&:last)
    holiday_off
    assert_equal [ 60, 0 ], [ @lesson.reload.reserved_credit_minutes, card ]
    ends
    assert_equal 22_936, earned.sum(&:last)
    assert_empty CardPayment.where(lesson: @lesson)
  end

  test "part from expired credit and part from the card: the same parts, and both are said" do
    batch.credit_uses.sole.update!(minutes: 30)
    @lesson.update_columns(reserved_credit_minutes: 30)
    holiday
    jobs
    travel 1.hour
    holiday_off
    assert_equal [ 30, 4000 ], [ @lesson.reload.reserved_credit_minutes, card ]
    assert_match(/is back on\. Your 30 min of credit pays for part of it, and S\$40 is charged to your card when it ends\.\z/, off_line)
    ends
    assert_equal 4000, CardPayment.where(lesson: @lesson).sole.charged_cents
    assert_equal 22_936, earned.sum(&:last)
  end

  test "part from expired credit and part from good credit another lesson took in between: that part goes on the card" do
    batch.credit_uses.sole.update!(minutes: 30)
    good = give_credit(lisa, 30)
    good.credit_uses.create!(lesson: @lesson, minutes: 30, status: "reserved")
    @lesson.update_columns(reserved_credit_minutes: 60)
    holiday
    assert_equal 30, good.reload.left_minutes
    other = create_confirmed(learner: :chloe, starts_at: t("2026-12-29 13:00"), ends_at: t("2026-12-29 13:30"), payer: lisa).reload
    assert_equal 30, other.reserved_credit_minutes
    travel 1.hour
    holiday_off
    assert_equal [ 30, 4000, 30 ], [ @lesson.reload.reserved_credit_minutes, card, other.reload.reserved_credit_minutes ]
  end

  test "part from expired credit and part from good credit still there: both come back" do
    batch.credit_uses.sole.update!(minutes: 30)
    good = give_credit(lisa, 30)
    good.credit_uses.create!(lesson: @lesson, minutes: 30, status: "reserved")
    @lesson.update_columns(reserved_credit_minutes: 60)
    holiday
    travel 1.hour
    holiday_off
    assert_equal [ 60, 0, 0 ], [ @lesson.reload.reserved_credit_minutes, card, good.reload.left_minutes ]
  end

  test "two lessons on the holiday with an hour each: one hour went to a later lesson meanwhile and stays there, each hour is used once" do
    first = @lesson.starts_at.in_time_zone + 3.hours
    weekly = RecurringSeries.create!(coach_profile: daniel, sport: sports(:tennis), learner: learners(:chloe), payer: lisa, status: "active",
                                     weekday: first.to_date.cwday, start_minute: first.hour * 60 + first.min, duration_minutes: 60,
                                     starts_on: first.to_date, rate_cents: 8000)
    Series::Extend.new(weekly, now: Time.current).call
    other = weekly.lessons.find_by!(starts_at: first)
    batch.credit_uses.create!(lesson: other, minutes: 60, status: "reserved")
    other.update_columns(reserved_credit_minutes: 60)
    holiday
    jobs
    assert_equal 22_936, earned.sum(&:last)
    travel 1.hour
    holiday_off
    # The hour the coach's holiday gave back goes first to a booked lesson the card would pay for (M158, part 2).
    later = CreditUse.joins(:credit_batch).find_by!(credit_batches: { source: Credits::KEPT_SOURCE, lesson_id: [ @lesson.id, other.id ] }).lesson
    assert_match(/Your 1 h of credit pays for part of them, and S\$80 is charged to your card as they end\.\z/, off_line)
    assert_equal [ 60, 60 ], [ [ @lesson.reload, other.reload ].sum(&:reserved_credit_minutes), later.reserved_credit_minutes ]
    ends
    travel_to other.ends_at + 1.minute
    jobs
    assert_equal 22_936, earned.sum(&:last)
    assert_equal 8000, CardPayment.where(lesson: [ @lesson, other ]).sum(:charged_cents)
  end

  test "set, off, set, off: once each" do
    2.times do
      holiday
      jobs
      travel 1.hour
      holiday_off
      jobs
    end
    assert_equal [ 60, 0 ], [ @lesson.reload.reserved_credit_minutes, card ]
    ends
    assert_equal 22_936, earned.sum(&:last)
    assert_empty CardPayment.where(lesson: @lesson)
  end

  test "the bank took the package's money before the holiday came off: the credit pays, and once used it is owed" do
    holiday
    jobs
    dispute
    travel 1.hour
    holiday_off
    assert_equal [ 60, 0 ], [ @lesson.reload.reserved_credit_minutes, card ]
    assert_nil owed
    ends
    assert_empty CardPayment.where(lesson: @lesson)
    assert_equal [ 22_936, 7_645 ], [ earned.sum(&:last), owed ]
  end

  { "after the lesson, the coach paid for it as expired" => true, "after the lesson, the coach paid for it as used" => false }.each do |title, paid_before|
    test "disputed #{title}: the hour is owed" do
      holiday
      jobs if paid_before
      travel 1.hour
      holiday_off
      ends
      dispute
      assert_equal 22_936, earned.sum(&:last)
      assert_equal paid_before ? 7_645 : 7_646, owed
    end
  end

  test "credit that went back to the card in the meantime doesn't come back to the lesson" do
    holiday
    batch = @purchase.credit_batch.reload
    batch.update!(paid_back_minutes: 180)
    travel 1.hour
    holiday_off
    assert_equal [ 0, 8000 ], [ @lesson.reload.reserved_credit_minutes, card ]
  end

  # The package's last day is today. Another lesson takes 150 of its 180 minutes while Chloe's is off, so 30 are left of her hour.
  def half_gone
    batch.update!(expires_on: Date.new(2026, 12, 12))
    holiday
    @other = create_confirmed(learner: :chloe, starts_at: t("2026-12-29 13:00"), ends_at: t("2026-12-29 15:30"), payer: lisa).reload
    assert_equal [ 150, 30 ], [ @other.reserved_credit_minutes, batch.left_minutes ]
    travel_to t("2026-12-13 09:00")
    jobs
  end

  # Of the package, each cent goes to Daniel once.
  def assert_package_paid_once
    travel_to @other.ends_at + 1.minute
    jobs
    assert_equal 22_936, earned.sum(&:last)
  end

  test "another lesson took part of the hour before its last day: what is left pays its part, and the card the rest" do
    half_gone
    assert_equal [ [ "package_credit_expired", 3_822 ] ], earned
    holiday_off
    assert_equal [ 30, 4000, 0 ], [ @lesson.reload.reserved_credit_minutes, card, batch.left_minutes ]
    assert_match(/is back on\. Your 30 min of credit pays for part of it, and S\$40 is charged to your card when it ends\.\z/, off_line)
    says = Coach::LessonCard.call(Lesson.find(@lesson.id), money: true)
    assert_equal [ "Paid with 30 min of credit, then by card", "You earn S$37.56", "Paid to your wallet on Sun 13 Dec" ],
                 [ says.dig(:credit, :part_line), says.dig(:money, :line), coach_line ]
    ends
    assert_equal [ [ "charged", 4000 ] ], CardPayment.where(lesson: @lesson).pluck(:status, :charged_cents)
    assert_equal [ [ "lesson_charge", 3_756 ] ], CoachEarning.where(lesson: @lesson).pluck(:source, :amount_cents)
    assert_equal [ [ "package_credit_expired", 3_822 ] ], earned
    assert_equal 150, @other.reload.reserved_credit_minutes
    assert_package_paid_once
  end

  test "a second holiday after the last day: the 30 minutes go to a later booked lesson (M158), and count once" do
    half_gone
    holiday_off
    jobs
    assert_equal [ 30, 4000 ], [ @lesson.reload.reserved_credit_minutes, card ]
    travel 1.hour
    holiday
    jobs
    later = CreditUse.joins(:credit_batch).find_by!(credit_batches: { source: Credits::KEPT_SOURCE, lesson_id: @lesson.id }, status: "reserved")
    assert_equal 30, later.minutes
    assert_not_includes [ @lesson.id, @other.id ], later.lesson_id
    holiday_off
    assert_equal [ 0, 8000, 30 ], [ @lesson.reload.reserved_credit_minutes, card, later.reload.minutes ]
    ends
    assert_equal 8000, CardPayment.where(lesson: @lesson, status: "charged").sum(:charged_cents)
    assert_package_paid_once
  end

  test "made longer once it is on again: the card pays for the longer part too" do
    half_gone
    holiday_off
    @lesson.reload.update!(ends_at: @lesson.starts_at + 90.minutes)
    assert_equal [ 30, 8000 ], [ @lesson.reload.reserved_credit_minutes, card ]
    ends
    assert_equal 8000, CardPayment.where(lesson: @lesson, status: "charged").sum(:charged_cents)
    assert_package_paid_once
  end

  test "a package paid upfront: the coach has its money already, and gets only the card's part" do
    @purchase.update!(payout: "upfront")
    Packages::Earn.bought(@purchase, now: Time.current)
    half_gone
    holiday_off
    ends
    assert_equal [ [ "package_upfront", 22_936 ] ], earned
    assert_equal [ [ "lesson_charge", 3_756 ] ], CoachEarning.where(lesson: @lesson).pluck(:source, :amount_cents)
  end

  test "what was left was paid back to the card in the meantime, as when the coach is removed: none of it comes back" do
    half_gone
    batch.update!(paid_back_minutes: 30)
    holiday_off
    assert_equal [ 0, 8000 ], [ @lesson.reload.reserved_credit_minutes, card ]
  end

  test "no card for the rest: the lesson is cancelled, as any other with a rest and no card" do
    PaymentCard.where(user: lisa).destroy_all
    half_gone
    holiday_off
    assert_equal [ 30, 4000 ], [ @lesson.reload.reserved_credit_minutes, card ]
    # An ordinary half hour of credit for a lesson of an hour, booked at the same moment.
    good = give_credit(lisa, 30)
    ordinary = create_confirmed(learner: :chloe, starts_at: @lesson.starts_at + 3.hours, ends_at: @lesson.starts_at + 4.hours, payer: lisa).reload
    assert_equal [ 30, 0 ], [ ordinary.reserved_credit_minutes, good.reload.left_minutes ]
    ends
    travel_to ordinary.ends_at + 1.minute
    jobs
    [ @lesson, ordinary ].each do |lesson|
      assert_equal [ "cancelled", "failed_hold", nil, 0 ],
                   [ lesson.reload.status, lesson.cancellation&.reason, lesson.unpaid_charge, lesson.card_payments.count ]
    end
  end

  # The credit's last day is today. A lesson that took all three hours while Chloe's was off is cancelled by Daniel after it,
  # so they come back for 4 weeks (M158), and other lessons take them.
  def given_to_others
    batch.update!(expires_on: Date.new(2026, 12, 12))
    holiday
    second = book_for_chloe("2026-12-29 13:00", 3.hours)
    assert_equal [ 180, 0 ], [ second.reserved_credit_minutes, batch.left_minutes ]
    travel_to t("2026-12-13 09:00")
    Lessons::CancelByCoach.new(daniel, second, reason: "other", scope: "this_lesson", now: Time.current).call
    jobs
    kept = CreditBatch.find_by!(lesson: second, source: Credits::KEPT_SOURCE)
    book_for_chloe("2026-12-30 13:00", kept.left_minutes.minutes) if kept.left_minutes.positive?
    assert_equal [ 180, 0 ], [ kept.reload.minutes, kept.left_minutes ]
  end

  def book_for_chloe(at, length) = create_confirmed(learner: :chloe, starts_at: t(at), ends_at: t(at) + length, payer: lisa).reload

  test "the hour came back with another lesson and went to others: the card pays for this one, and Lisa reads it" do
    given_to_others
    holiday_off
    assert_match(/is back on\. S\$80 is charged to your card when it ends\.\z/, off_line)
    assert_equal [ 0, 8000 ], [ @lesson.reload.reserved_credit_minutes, card ]
    ends
    assert_equal 8000, CardPayment.where(lesson: @lesson, status: "charged").sum(:charged_cents)
    assert_equal 22_936, earned.sum(&:last)
  end

  # The lesson's own hour, taken by another in time, or the hour that came back with another.
  { "its own hour was taken" => false, "the hour came back with another lesson" => true }.each do |title, came_back|
    test "#{title}, and no card: the lesson is cancelled, as any other that a card must pay" do
      if came_back then given_to_others
      else
        batch.update!(expires_on: Date.new(2026, 12, 12))
        holiday
        book_for_chloe("2026-12-29 13:00", 3.hours)
        travel_to t("2026-12-13 09:00")
      end
      PaymentCard.where(user: lisa).destroy_all
      holiday_off
      ends
      assert_equal [ "cancelled", "failed_hold", nil, 0 ],
                   [ @lesson.reload.status, @lesson.cancellation&.reason, @lesson.unpaid_charge, @lesson.card_payments.count ]
    end
  end

  test "of a lesson of 2 hours, 1 hour came back with another lesson: no minute is there twice, and none is lost" do
    @lesson.update!(ends_at: @lesson.starts_at + 2.hours)
    CreditUse.find_by!(lesson: @lesson, credit_batch: batch).update!(minutes: 120)
    @lesson.update_columns(reserved_credit_minutes: 120)
    batch.update!(expires_on: Date.new(2026, 12, 12))
    holiday
    other = book_for_chloe("2026-12-29 13:00", 1.hour)
    assert_equal [ 60, 120 ], [ other.reserved_credit_minutes, batch.left_minutes ]
    travel_to t("2026-12-13 09:00")
    Lessons::CancelByCoach.new(daniel, other, reason: "other", scope: "this_lesson", now: Time.current).call
    holiday_off
    assert_equal [ 120, 0 ], [ @lesson.reload.reserved_credit_minutes, card ]
    held = CreditUse.where(status: "reserved", lesson: Lesson.where(payer: lisa)).sum(:minutes)
    free = CreditBatch.where(payer: lisa).bookable(Credits.today(Time.current)).sum(&:left_minutes)
    assert_equal 180, held + free
  end

  test "of a lesson's 2 hours, 1 came back with another lesson and is used: the other hour pays its part, and the card the rest" do
    @lesson.update!(ends_at: @lesson.starts_at + 2.hours)
    CreditUse.find_by!(lesson: @lesson, credit_batch: batch).update!(minutes: 120)
    @lesson.update_columns(reserved_credit_minutes: 120)
    batch.update!(expires_on: Date.new(2026, 12, 12))
    holiday
    other = book_for_chloe("2026-12-29 13:00", 2.hours)
    travel_to t("2026-12-13 09:00")
    Lessons::CancelByCoach.new(daniel, other, reason: "other", scope: "this_lesson", now: Time.current).call
    jobs
    kept = CreditBatch.find_by!(lesson: other, source: Credits::KEPT_SOURCE)
    book_for_chloe("2026-12-30 13:00", kept.left_minutes.minutes) if kept.left_minutes.positive?
    assert_equal [ 120, 0 ], [ kept.reload.minutes, kept.left_minutes ]
    holiday_off
    assert_equal [ 60, 8000 ], [ @lesson.reload.reserved_credit_minutes, card ]
    jobs
    assert_equal [ 60, 8000 ], [ @lesson.reload.reserved_credit_minutes, card ]
  end

  test "a promo code pays what the credit leaves: on again, the lesson takes back what it had and no more of the other credit" do
    CreditUse.find_by!(lesson: @lesson, credit_batch: batch).update!(minutes: 30)
    @lesson.update_columns(reserved_credit_minutes: 30, promo_code_id: PromoCode.create!(code: "FORTY", coach_profile: daniel, amount_off_cents: 4000).id)
    assert_equal 0, card
    batch.update!(expires_on: Date.new(2026, 12, 12))
    holiday
    book_for_chloe("2026-12-29 13:00", 165.minutes)
    assert_equal 15, batch.left_minutes
    travel_to t("2026-12-13 09:00")
    good = give_credit(lisa, 600)
    holiday_off
    assert_equal [ 30, 0, 15 ], [ @lesson.reload.reserved_credit_minutes, card, CreditUse.find_by!(lesson: @lesson, credit_batch: good).minutes ]
  end
end
