require "test_helper"

# M158, part 2: an hour booked in time that has passed its last day comes back for 4 weeks when the
# coach cancels the lesson. Sarah's 3 hours cost S$419.26: the fee is S$17.10, so S$402.16 is Daniel's, S$134.05 an hour.
class CreditsKeptWhenCoachCancelsTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @fake = Payments::Fake.new
    Payments.gateway = @fake
    travel_to t("2026-11-02 10:00")
    give_card(sarah)
    package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 3, price_cents: 41_926, payout: "per_lesson", expiry_weeks: 4)
    run = Packages::Buy.new(PackageLink.create!(coach_profile: daniel, package: package), sarah, now: Time.current)
    intent_id = run.start[:intent_id]
    @fake.approve(intent_id)
    run.finish(intent_id)
    @purchase = PackagePurchase.find_by!(intent_id: intent_id)
    @lesson = book("2026-12-14 13:00")
    assert_equal 60, @lesson.reserved_credit_minutes
  end
  teardown { Payments.gateway = nil }

  def daniel = coach_profiles(:daniel)
  def sarah = users(:sarah_koh)
  def book(at) = create_confirmed(learner: :sarah_koh, starts_at: t(at), ends_at: t(at) + 1.hour).reload.tap { mine << _1.id }
  def mine = @mine ||= []

  def cancel(lesson, at:)
    travel_to t(at)
    Lessons::CancelByCoach.new(daniel, lesson, reason: "other", scope: "this_lesson", now: Time.current).call
    jobs
  end

  # Everything that runs by itself, twice.
  def jobs = 2.times { [ CardHoldsJob, CardChargesJob, PackageCreditsJob, LapseRequestsJob ].each(&:perform_now) }

  def teach(lesson)
    [ lesson.starts_at - 6.days, lesson.ends_at + 1.minute ].each do |at|
      travel_to [ at, Time.current ].max
      jobs
    end
    assert_equal "completed", lesson.reload.status
  end

  def kept(lesson = @lesson) = CreditBatch.find_by(lesson: lesson, source: Credits::KEPT_SOURCE)
  def bookable = Credits.balance(payer_id: sarah.id, coach_profile_id: daniel.id, sport_id: sports(:tennis).id, now: Time.current).minutes
  def coach_got = CoachEarning.where(package_purchase: @purchase).or(CoachEarning.where(lesson_id: mine)).sum(:amount_cents)
  def assert_card_untouched = assert_empty(CardPayment.where(lesson_id: mine))

  # What Payments says of her credit, newest first.
  def payments
    [ 2027, 2026 ].flat_map { |year| Student::PaymentHistory.new(sarah, year: year).months.flat_map(&:rows) }.uniq
                  .filter_map { _1.lines.last[/\A[\d.]+ credits? (expired unused|refunded|used)/] }
  end

  test "Payments says each of the three hours once: two expired, and the one that came back" do
    cancel(@lesson, at: "2026-12-12 13:00")
    assert_equal [ "1 credit refunded", "2 credits expired unused" ], payments
    travel_to t("2027-01-10 12:00")
    assert_equal [ "1 credit expired unused", "1 credit refunded", "2 credits expired unused" ], payments
  end

  # All three hours are past their last day: two were never booked, and the third is the lesson's.
  { "2 days" => "2026-12-12 13:00", "1 hour" => "2026-12-14 12:00" }.each do |before, at|
    test "cancelled #{before} before: the hour comes back for 4 weeks, and the coach is paid for it once" do
      cancel(@lesson, at: at)
      assert_equal [ 60, t(at).to_date + 28 ], kept.then { [ _1.minutes, _1.expires_on ] }
      assert_equal 60, bookable
      assert_equal 40_216, coach_got
    end
  end

  test "used within the 4 weeks, for a lesson after them too: nothing on the card, and the coach isn't paid again" do
    cancel(@lesson, at: "2026-12-12 13:00")
    travel_to t("2027-01-09 22:00")
    again = book("2027-01-20 13:00")
    assert_equal 60, again.reserved_credit_minutes
    teach(again)
    assert_card_untouched
    assert_equal [ 40_216, 0 ], [ coach_got, bookable ]
  end

  test "it goes at once to a lesson already booked, which the card would have paid for" do
    next_one = book("2026-12-28 13:00")
    # The two other hours of the package are taken, too.
    assert_equal 60, next_one.reserved_credit_minutes
    third = book("2026-12-29 13:00")
    travel_to t("2026-12-05 10:00")
    by_card = book("2026-12-30 13:00")
    assert_equal [ 60, 0 ], [ third.reserved_credit_minutes, by_card.reserved_credit_minutes ]
    perform_enqueued_jobs { cancel(@lesson, at: "2026-12-12 13:00") }
    assert_equal 60, by_card.reload.reserved_credit_minutes
  end

  test "not used: it runs out again, and the coach is paid no more" do
    cancel(@lesson, at: "2026-12-12 13:00")
    travel_to t("2027-01-10 00:30")
    jobs
    assert_equal [ 0, 40_216 ], [ bookable, coach_got ]
  end

  test "the coach cancels a second time, after the 4 weeks: it comes back again, from that day" do
    cancel(@lesson, at: "2026-12-12 13:00")
    again = book("2027-01-20 13:00")
    cancel(again, at: "2027-01-19 13:00")
    assert_equal [ 60, Date.new(2027, 2, 16) ], kept(again).then { [ _1.minutes, _1.expires_on ] }
    assert_equal [ 60, 40_216 ], [ bookable, coach_got ]
  end

  test "part of the hour from expired credit and part not: only the expired part is new, the other keeps its last day" do
    CreditUse.where(lesson: @lesson).sole.update!(minutes: 30)
    lasting = give_credit(sarah, 30, expires_on: Date.new(2027, 6, 1))
    lasting.credit_uses.create!(lesson: @lesson, minutes: 30, status: "reserved")
    cancel(@lesson, at: "2026-12-12 13:00")
    assert_equal [ 30, 30, 60 ], [ kept.minutes, lasting.reload.left_minutes, bookable ]
    assert_equal Date.new(2027, 6, 1), lasting.expires_on
  end

  test "a holiday cancels it: the same, and taken off again the hour isn't there twice" do
    day = Date.new(2026, 12, 14)
    travel_to t("2026-12-12 08:45")
    Holidays::Set.new(daniel, starts_on: day, ends_on: day, now: Time.current).call
    jobs
    assert_equal [ 60, Date.new(2027, 1, 9) ], kept.then { [ _1.minutes, _1.expires_on ] }

    # As a weekly lesson comes back (Holidays::Change#bring_back).
    @lesson.reload.cancellation.destroy!
    @lesson.reload.update!(status: "confirmed")
    assert_equal [ 60, nil, 0 ], [ @lesson.reload.reserved_credit_minutes, kept, bookable ]
    teach(@lesson)
    assert_card_untouched
    assert_equal 40_216, coach_got
  end

  test "on again after another lesson took the hour: that one keeps it, and this one goes on the card" do
    travel_to t("2026-12-12 08:45")
    day = Date.new(2026, 12, 14)
    Holidays::Set.new(daniel, starts_on: day, ends_on: day, now: Time.current).call
    other = book("2026-12-20 13:00")
    assert_equal 60, other.reserved_credit_minutes
    @lesson.reload.cancellation.destroy!
    @lesson.reload.update!(status: "confirmed")
    assert_equal [ 0, 60, 0 ], [ @lesson.reload.reserved_credit_minutes, other.reload.reserved_credit_minutes, bookable ]
    assert_equal [ "1 credit refunded", "2 credits expired unused" ], payments, "the hour the other lesson has didn't expire"
  end

  # Four hours booked with three paid for: Daniel has S$402.16 for three, and S$80 less its fee for the fourth.
  test "a lesson that had all three hours is cancelled after their last day, then the first is on again: no hour is there twice" do
    travel_to t("2026-11-25 10:00")
    Holidays::Set.new(daniel, starts_on: Date.new(2026, 12, 14), ends_on: Date.new(2026, 12, 14), now: Time.current).call
    long = ->(at) { create_confirmed(learner: :sarah_koh, starts_at: t(at), ends_at: t(at) + 3.hours).reload.tap { mine << _1.id } }
    second = long.("2026-12-20 13:00")
    assert_equal 180, second.reserved_credit_minutes
    cancel(second, at: "2026-12-12 08:45")
    assert_equal 180, bookable
    @lesson.reload.cancellation.destroy!
    @lesson.reload.update!(status: "confirmed")
    assert_equal [ 60, 120 ], [ @lesson.reload.reserved_credit_minutes, bookable ]
    third = long.("2026-12-28 13:00")
    assert_equal [ 120, 0 ], [ third.reserved_credit_minutes, bookable ]
    [ @lesson, third ].each { teach(_1) }
    assert_equal [ [ third.id, "charged", 8000 ] ], CardPayment.where(lesson_id: mine).pluck(:lesson_id, :status, :charged_cents)
    assert_equal 40_216 + 7612, coach_got
  end

  test "on again with other credit, then the student cancels: that credit comes back, and the hour of before isn't said again" do
    travel_to t("2026-12-12 08:45")
    day = Date.new(2026, 12, 14)
    Holidays::Set.new(daniel, starts_on: day, ends_on: day, now: Time.current).call
    book("2026-12-20 13:00")
    @lesson.reload.cancellation.destroy!
    @lesson.reload.update!(status: "confirmed")
    lasting = give_credit(sarah, 60, expires_on: Date.new(2027, 6, 1))
    Credits::Settle.new(@lesson.reload, now: Time.current).call
    assert_equal [ 60, 0 ], [ @lesson.reload.reserved_credit_minutes, lasting.reload.left_minutes ]
    travel_to t("2026-12-13 08:45")
    Lessons::CancelByStudent.new(sarah, @lesson, scope: "this_lesson", now: Time.current).call
    assert_equal 60, bookable
    assert_equal "1 credit refunded, 1 left", coach_reads
    assert_no_match(/other|comes back/, student_reads)
  end

  # Whichever is on again first has the hour; the other goes on the card. Daniel is paid for both: the hour, and S$80 less
  # its fee.
  { "the lesson that gave the hour" => [ true, 60, 0 ], "the lesson that took it" => [ false, 0, 60 ] }.each do |first, (gave_first, *minutes)|
    test "both lessons are cancelled by holidays, and #{first} is on again first: it has the hour, and the card pays the other" do
      holiday = ->(day) { Holidays::Set.new(daniel, starts_on: day, ends_on: day, now: Time.current).call }
      travel_to t("2026-12-12 08:45")
      holiday.(Date.new(2026, 12, 14))
      other = book("2026-12-20 13:00")
      holiday.(Date.new(2026, 12, 20))
      assert_equal 60, bookable
      # As one holiday brings them back (Holidays::Change#bring_back): both read before the first is on again.
      (gave_first ? [ @lesson, other ] : [ other, @lesson ]).each(&:reload).each do |lesson|
        lesson.cancellation.destroy!
        lesson.update!(status: "confirmed")
      end
      assert_equal [ *minutes, 0 ], [ @lesson.reload.reserved_credit_minutes, other.reload.reserved_credit_minutes, bookable ]
      [ @lesson, other ].each { teach(_1) }
      by_card = gave_first ? other : @lesson
      assert_equal [ [ by_card.id, "charged", 8000 ] ], CardPayment.where(lesson_id: mine).pluck(:lesson_id, :status, :charged_cents)
      assert_equal 40_216 + 7612, coach_got
    end
  end

  test "the lesson that took it had half its hour elsewhere, and other credit has come since: that pays all of it, and the card nothing" do
    CreditUse.where(lesson: @lesson).sole.update!(minutes: 30)
    give_credit(sarah, 30, expires_on: Date.new(2027, 6, 1)).credit_uses.create!(lesson: @lesson, minutes: 30, status: "reserved")
    cancel(@lesson, at: "2026-12-12 13:00")
    other = book("2026-12-20 13:00")
    assert_equal [ 60, 0 ], [ other.reserved_credit_minutes, bookable ]
    cancel(other, at: "2026-12-12 14:00")
    give_credit(sarah, 60, expires_on: Date.new(2027, 7, 1))
    [ @lesson, other ].each(&:reload).each do |lesson|
      lesson.cancellation.destroy!
      lesson.update!(status: "confirmed")
    end
    assert_equal [ 60, 60, 0 ], [ @lesson.reload.reserved_credit_minutes, other.reload.reserved_credit_minutes, bookable ]
  end

  # What removing the coach leaves the coach, what counts as paid back of the package's own credit, and what went to the card. More: kept_paid_back_test.rb.
  def remove
    StaffMember.find_or_create_by!(email: "nina@hicoach.app") { |staff| staff.user = users(:nina) }.update!(approves_payouts: true)
    Admin::CoachRemovals.remove(daniel, reason: "Stopped answering students", by: users(:nina), now: Time.current)
    jobs
    2.times { CardRefundsJob.perform_now }
    [ coach_got, @purchase.reload.paid_back_cents, @fake.refunds.values.sum { _1[:amount_cents] } ]
  end

  test "HiCoach removes the coach after the coach cancelled: the hour booked again goes back to the card once, and comes off the coach" do
    cancel(@lesson, at: "2026-12-12 13:00")
    assert_equal 60, book("2026-12-20 13:00").reserved_credit_minutes
    assert_equal [ 40_216 - 13_405, 0, 13_405 ], remove
  end

  test "on again before HiCoach removes the coach: the lesson's hour goes back to the card once, and comes off the coach once" do
    travel_to t("2026-12-12 08:45")
    day = Date.new(2026, 12, 14)
    Holidays::Set.new(daniel, starts_on: day, ends_on: day, now: Time.current).call
    jobs
    @lesson.reload.cancellation.destroy!
    @lesson.reload.update!(status: "confirmed")
    coach, back, sent = remove
    assert_equal [ 40_216, true, back ], [ coach + back, back.between?(13_405, 13_406), sent ]
  end

  test "the student cancels in time, or the coach because the student asked: unchanged, the hour is gone" do
    travel_to t("2026-12-12 08:45")
    Lessons::CancelByStudent.new(sarah, @lesson, scope: "this_lesson", now: Time.current).call
    jobs
    assert_equal [ nil, 0, 40_216 ], [ kept, bookable, coach_got ]
  end

  test "cancelled before the credit's last day: it goes back as it always did" do
    cancel(@lesson, at: "2026-11-20 13:00")
    assert_nil kept
    assert_equal [ 180, 0 ], [ bookable, coach_got ]
  end

  test "the coach reads it before cancelling, and the student after" do
    travel_to t("2026-12-12 08:45")
    lines = Cancellations::OutcomeLines.new(@lesson, Cancellations::Rules.decide(lesson: @lesson, kind: "coach_other", now: Time.current),
                                            Lessons::Payment.new(@lesson, now: Time.current)).lines(coach_connected: false, student_connected: false, google: false)
    assert_includes lines.join(" "), "Sarah isn't charged. 1 h of credit goes back to Sarah's credits, to book with until Sat 9 Jan."
    cancel(@lesson, at: "2026-12-12 08:45")
    assert_includes Notification.find_by!(user: sarah, kind: "lesson_cancelled_by_coach").body,
                    "Nothing is charged. Your 1 h of credit for the lesson comes back, to book with until 9 Jan 2027."
  end

  def coach_reads(lesson = @lesson) = Coach::LessonDetails.new(daniel, Lesson.find(lesson.id), now: Time.current).call[:payment][:line]
  def student_reads(user = sarah) = Student::LessonPage.new(Lesson.find(@lesson.id), user, now: Time.current).intro

  test "the coach's page says that the hour went back, also after it was booked again and its 4 weeks are over" do
    cancel(@lesson, at: "2026-12-12 13:00")
    assert_equal "1 credit refunded, 1 left", coach_reads
    again = book("2026-12-20 13:00")
    assert_equal "1 credit refunded, 1 left", coach_reads
    Lessons::CancelByStudent.new(sarah, again, scope: "this_lesson", now: Time.current).call
    travel_to t("2027-01-15 13:00")
    assert_equal "1 credit refunded, 1 left", coach_reads
  end

  test "the coach's page when the student cancelled: the hour expired" do
    travel_to t("2026-12-12 08:45")
    Lessons::CancelByStudent.new(sarah, @lesson, scope: "this_lesson", now: Time.current).call
    assert_equal "Sarah's 1 h of credit has expired", coach_reads
  end

  test "the coach's page when half was past its last day and half not: all of it went back" do
    CreditUse.where(lesson: @lesson).sole.update!(minutes: 30)
    give_credit(sarah, 30, expires_on: Date.new(2027, 6, 1)).credit_uses.create!(lesson: @lesson, minutes: 30, status: "reserved")
    cancel(@lesson, at: "2026-12-12 13:00")
    assert_equal "1 credit refunded, 1 left", coach_reads
  end

  test "HiCoach removes the coach later: the page says that an hour nobody paid for can't be used" do
    CreditUse.where(lesson: @lesson).sole.update!(credit_batch: give_credit(sarah, 60, source: "weather", expires_on: Date.new(2026, 12, 1)))
    cancel(@lesson, at: "2026-12-12 13:00")
    remove
    assert_includes student_reads, "Nothing is charged. Your 1 h of credit for the lesson can't be used: Daniel is no longer on HiCoach."
  end

  test "the 4 weeks were over before HiCoach removes the coach: the page still says until when it was there" do
    cancel(@lesson, at: "2026-12-12 13:00")
    travel_to t("2027-01-15 13:00")
    remove
    assert_includes student_reads, "Your 1 h of credit for the lesson comes back, to book with until 9 Jan."
  end

  test "used before HiCoach removes the coach: the page still says it came back" do
    cancel(@lesson, at: "2026-12-12 13:00")
    teach(book("2026-12-20 13:00"))
    remove
    assert_includes student_reads, "Your 1 h of credit for the lesson comes back."
  end

  test "the hour goes straight to a lesson booked on a card: neither the notice nor the page says it is there to book with" do
    travel_to t("2026-12-12 08:45")
    later = book("2026-12-20 13:00")
    assert_equal 0, later.reserved_credit_minutes
    cancel(@lesson, at: "2026-12-12 08:50")
    assert_equal [ 60, 0 ], [ later.reload.reserved_credit_minutes, bookable ]
    line = "Nothing is charged. Your 1 h of credit for the lesson comes back."
    said = Notification.find_by!(user: sarah, kind: "lesson_cancelled_by_coach").body
    assert_includes said, "#{line} 1 h of the credit that came back now pays for your coming lessons, in place of your card."
    page = Student::LessonPage.new(Lesson.find(@lesson.id), sarah, now: Time.current).intro
    assert_includes page, line
    [ said, page ].each { assert_no_match(/to book with/, _1) }
  end

  def no_show(at: @lesson.starts_at + 15.minutes)
    travel_to at
    NoShows::Report.new(sarah, @lesson.reload, now: Time.current).call
    NoShows::Answer.new(@lesson, agree: true, now: Time.current, by: daniel.user).call
    jobs
  end

  test "the coach didn't show up: the hour comes back for 4 weeks, the coach is paid once, and the student reads it" do
    no_show
    assert_equal [ 60, Date.new(2027, 1, 11), 60, 40_216 ], [ kept.minutes, kept.expires_on, bookable, coach_got ]
    line = "Nothing is charged. Your 1 h of credit for the lesson comes back, to book with until 11 Jan 2027."
    assert_includes Notification.find_by!(user: sarah, kind: "no_show_accepted").body, line
    assert_includes Student::LessonPage.new(Lesson.find(@lesson.id), sarah, now: Time.current).intro, line
    later = book("2027-01-05 13:00")
    assert_equal [ 60, 0 ], [ later.reserved_credit_minutes, bookable ]
    teach(later)
    assert_card_untouched
    assert_equal 40_216, coach_got
  end

  test "nobody answered the no-show report by midnight: the same" do
    travel_to @lesson.starts_at + 15.minutes
    NoShows::Report.new(sarah, @lesson.reload, now: Time.current).call
    travel_to t("2026-12-15 00:01")
    2.times { NoShows::AcceptUnanswered.new(now: Time.current).call }
    jobs
    assert_equal [ 60, 60, 40_216 ], [ kept.minutes, bookable, coach_got ]
  end

  test "HiCoach decides the lesson went ahead after all: the hour is used, once, and the button says so" do
    CreditUse.where(lesson: @lesson).sole.update!(minutes: 30)
    @lesson.update_columns(reserved_credit_minutes: 30)
    no_show
    assert_equal 30, bookable
    after_all = Disagreements::ChargeAfterAll.new(@lesson.reload, now: Time.current)
    assert_match(/\ACharge it after all: S\$80, /, after_all.label)
    after_all.call
    assert_equal [ 30, nil, 0 ], [ @lesson.reload.reserved_credit_minutes, kept, bookable ]
    teach(@lesson)
    # Half by card: S$40 less S$2.44.
    assert_equal 4000, CardPayment.where(lesson: @lesson).sum(:charged_cents)
    assert_equal 40_216 + 3_756, coach_got
  end

  test "another lesson has the hour since: staff read that S$80 can't be charged, and that is what the card pays after all" do
    no_show
    book("2027-01-05 13:00")
    after_all = -> { Disagreements::ChargeAfterAll.new(Lesson.find(@lesson.id), now: Time.current) }
    sarah.update!(switched_off_at: Time.current)
    assert_equal 8000, after_all.call.not_charged_cents
    sarah.update!(switched_off_at: nil)
    after_all.call.call
    assert_equal 8000, Lessons::Payment.new(Lesson.find(@lesson.id), now: Time.current).card_cents
  end

  def dispute(status = "REQUIRES_RESPONSE")
    @fake.dispute_becomes("dst_1", intent_id: @purchase.intent_id, stage: "CHARGEBACK", status: status, amount_cents: 41_926)
    Payments::Chargeback.new("dst_1", now: Time.current).call
  end

  def owed = UnpaidCharge.owing.where(package_purchase: @purchase).sum(:amount_cents)
  def told(kind) = Notification.where(user: sarah, kind: kind).map { _1.data["minutes"] }

  test "her bank takes the S$419.26 back: the hour ends with it, and is there again if HiCoach wins" do
    cancel(@lesson, at: "2026-12-12 13:00")
    dispute
    assert_equal [ 0, 0, [ 60 ] ], [ bookable, owed, told("package_payment_taken_back") ]
    2.times { dispute("WON") }
    assert_equal [ 60, Date.new(2027, 1, 9), [ 60 ] ], [ bookable, kept.expires_on, told("package_payment_given_back") ]
    assert_equal 40_216, coach_got
  end

  test "the hour is used, then her bank takes the money back: she owes what Daniel had for it, once" do
    cancel(@lesson, at: "2026-12-12 13:00")
    teach(book("2026-12-20 13:00"))
    2.times { dispute }
    assert_equal [ 0, 13_405 ], [ bookable, owed ]
    dispute("WON")
    assert_equal [ 0, 0, 40_216 ], [ bookable, owed, coach_got ]
  end

  test "booked again when her bank takes the money back: that lesson keeps it, and it is taken once the lesson is off" do
    cancel(@lesson, at: "2026-12-12 13:00")
    again = book("2026-12-20 13:00")
    dispute
    assert_equal 60, again.reload.reserved_credit_minutes
    travel_to t("2026-12-15 13:00")
    Lessons::CancelByStudent.new(sarah, again, scope: "this_lesson", now: Time.current).call
    assert_equal [ 0, 0 ], [ bookable, owed ]
    dispute("WON")
    assert_equal 60, bookable
  end

  test "her bank takes the money on the hour's last day: it can't be booked with any more; the day after, there is nothing to take" do
    cancel(@lesson, at: "2026-12-12 13:00")
    travel_to t("2027-01-10 09:00")
    dispute
    assert_empty told("package_payment_taken_back")
    dispute("WON")
    travel_to t("2027-01-09 22:00")
    assert_equal 60, bookable
    dispute
    assert_equal [ 0, [ 60 ] ], [ bookable, told("package_payment_taken_back") ]
  end

  test "her bank has the money when she cancels on the credit's last day: the lesson says why the hour can't be booked" do
    travel_to t("2026-11-20 10:00")
    dispute
    travel_to t("2026-11-30 20:00")
    Lessons::CancelByStudent.new(sarah, @lesson, scope: "this_lesson", now: Time.current).call
    assert_match "Your 1 h of unused credit can't be booked: your bank took back the payment for the package.",
                 Student::PaymentLine.new(Lesson.find(@lesson.id), sarah).call
  end

  test "a lesson cancelled on its credit's last day pays the coach nothing for it; from the day after, it counts as expired" do
    assert_equal [ false, true ], [ "2026-11-30 23:00", "2026-12-01 00:01" ].map { Credits.expired_pays_coach?(@lesson, on: t(_1)) }
  end

  test "an hour that came back is on its last day when the first lesson that had it is on again: that lesson has it, and it isn't there twice" do
    travel_to t("2026-11-05 10:00")
    first = book("2027-01-20 13:00")
    book("2026-12-28 13:00")
    cancel(first, at: "2026-11-10 10:00")
    second = book("2026-12-15 13:00")
    assert_equal [ 60, 0 ], [ second.reserved_credit_minutes, bookable ]
    cancel(second, at: "2026-12-12 13:00")
    assert_equal 60, bookable
    travel_to t("2027-01-09 20:00")
    first.reload.cancellation.destroy!
    first.reload.update!(status: "confirmed")
    assert_equal [ 60, 0 ], [ first.reload.reserved_credit_minutes, bookable ]
  end

  test "her bank takes the money while another lesson has the hour: nothing is taken from her, and she isn't told that it is" do
    cancel(@lesson, at: "2026-12-12 13:00")
    again = book("2026-12-20 13:00")
    dispute
    assert_equal [ 0, 60 ], [ kept.left_minutes, again.reload.reserved_credit_minutes ]
    assert_empty told("package_payment_taken_back")
  end

  test "HiCoach wins: the hour goes at once to a lesson she booked meanwhile, which the card would have paid for" do
    cancel(@lesson, at: "2026-12-12 13:00")
    dispute
    by_card = book("2026-12-30 13:00")
    assert_equal 0, by_card.reserved_credit_minutes
    perform_enqueued_jobs { dispute("WON") }
    assert_equal 60, by_card.reload.reserved_credit_minutes
  end

  test "her bank has the money when the coach cancels: nothing to book with, and the hour comes if HiCoach wins" do
    travel_to t("2026-12-12 08:45")
    dispute
    cancel(@lesson, at: "2026-12-12 13:00")
    assert_equal 0, bookable
    assert_includes Notification.find_by!(user: sarah, kind: "lesson_cancelled_by_coach").body, "doesn't come back"
    dispute("WON")
    assert_equal [ 60, Date.new(2027, 1, 9) ], [ bookable, kept.expires_on ]
    jobs
    assert_equal 40_216, coach_got
  end

  test "her bank has the money when the coach cancels: who paid reads no hour refunded until HiCoach wins, and neither does the other parent" do
    travel_to t("2026-12-12 08:45")
    dispute
    cancel(@lesson, at: "2026-12-12 13:00")
    says = ->(user) { Student::PaymentLine.new(Lesson.find(@lesson.id), user).then { [ _1.call, _1.short ] } }
    others = [ "1 of Sarah's credits refunded", "Cancelled. 1 of Sarah's credits refunded" ]
    assert_equal [ [ "Nothing charged", "Cancelled" ] ] * 2, [ says.(sarah), says.(users(:priya)) ]
    dispute("WON")
    assert_equal [ [ "1 credit refunded", "Cancelled. 1 credit refunded" ], others ], [ says.(sarah), says.(users(:priya)) ]
  end

  test "on again while her bank has the money: the lesson has its hour, and not a second one" do
    travel_to t("2026-12-12 08:45")
    dispute
    Holidays::Set.new(daniel, starts_on: Date.new(2026, 12, 14), ends_on: Date.new(2026, 12, 14), now: Time.current).call
    assert_equal 0, bookable
    @lesson.reload.cancellation.destroy!
    @lesson.reload.update!(status: "confirmed")
    assert_equal [ 60, nil ], [ @lesson.reload.reserved_credit_minutes, kept ]
    dispute("WON")
    assert_equal 0, bookable
  end

  test "the coach cancels twice: the second hour still follows the package" do
    cancel(@lesson, at: "2026-12-12 13:00")
    again = book("2027-01-08 13:00").tap { |lesson| lesson.update!(starts_at: t("2027-01-20 13:00"), ends_at: t("2027-01-20 14:00")) }
    cancel(again, at: "2027-01-19 13:00")
    dispute
    assert_equal [ 0, 0 ], [ bookable, owed ]
    dispute("WON")
    assert_equal 60, bookable
    teach(book("2027-01-25 13:00"))
    dispute("LOST")
    assert_equal 13_405, owed
  end

  test "another lesson took the hour and the holiday came off: taught, then disputed, she owes it" do
    travel_to t("2026-12-12 08:45")
    Holidays::Set.new(daniel, starts_on: Date.new(2026, 12, 14), ends_on: Date.new(2026, 12, 14), now: Time.current).call
    other = book("2026-12-20 13:00")
    @lesson.reload.cancellation.destroy!
    @lesson.reload.update!(status: "confirmed")
    assert_equal 0, @lesson.reload.reserved_credit_minutes
    teach(other)
    dispute
    assert_equal 13_405, owed
  end

  # The lesson's hour, half from the package and half from other credit that has expired too.
  def half_from(batch)
    CreditUse.where(lesson: @lesson).sole.update!(minutes: 30)
    batch.credit_uses.create!(lesson: @lesson, minutes: 30, status: "reserved")
  end

  test "half of the hour was credit for weather: only the package's half follows its dispute" do
    half_from(give_credit(sarah, 30, source: "weather", expires_on: Date.new(2026, 12, 1)))
    cancel(@lesson, at: "2026-12-12 13:00")
    assert_equal 60, bookable
    dispute
    assert_equal 30, bookable
    dispute("WON")
    teach(book("2026-12-20 13:00"))
    dispute("LOST")
    assert_equal 6_702, owed
  end

  test "half of the hour from each of two packages: each half follows its own dispute" do
    other = PackagePurchase.create!(@purchase.attributes.except("id", "package_link_id").merge("intent_id" => "int_other"))
    half_from(give_credit(sarah, 180, expires_on: Date.new(2026, 11, 30), package_purchase: other))
    travel_to t("2026-12-12 08:45")
    dispute
    cancel(@lesson, at: "2026-12-12 13:00")
    assert_equal 30, bookable
    dispute("WON")
    assert_equal 60, bookable
    # On again, and off again: the hour is there once.
    @lesson.reload.cancellation.destroy!
    @lesson.reload.update!(status: "confirmed")
    assert_equal [ 60, 0 ], [ @lesson.reload.reserved_credit_minutes, bookable ]
    cancel(@lesson, at: "2026-12-13 13:00")
    assert_equal 60, bookable
    teach(book("2026-12-20 13:00"))
    dispute("LOST")
    assert_equal 6_702, owed
  end
end
