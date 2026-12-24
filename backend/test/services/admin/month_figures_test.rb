require "test_helper"

# HiCoach's own figures for a month (Q20). Sums worked by hand: S$80 is S$3.88 for HiCoach (3.6% and S$1) and S$76.12 for the
# coach, and Airwallex keeps S$3.14 of it (3.3% and S$0.50).
class AdminMonthFiguresTest < ActiveSupport::TestCase
  setup do
    Payments.gateway = @bank = Payments::Fake.new
    travel_to t("2026-12-08 10:00")
    # Only this test's money: the sample world has earnings that no payment stands behind.
    CoachEarning.delete_all
    MoneyMove.delete_all
    give_card(sarah)
  end
  teardown { Payments.gateway = nil }

  def sarah = users(:sarah_koh)
  def daniel = coach_profiles(:daniel)
  def staff = @staff ||= User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: [ "admin" ], password: "correct-horse").tap { StaffMember.create!(email: _1.email, user: _1, approves_payouts: true) }

  def figures(month = "2026-12") = Admin::MonthFigures.new(Admin::MonthFigures.month_from(month))
  # Each figure that isn't 0, and that the parts agree.
  def read(month = "2026-12")
    figures(month).then do |it|
      assert_equal 0, it.unexplained_cents
      it.parts.values.map { |rows| rows.reject { _1.cents.zero? }.to_h { [ _1.key.to_sym, _1.cents ] } }
    end
  end

  # The file's rows, without the headings.
  def file = figures.to_csv.split("\r\n").drop(1).map { JSON.parse("[#{_1}]") }

  # Taught and charged S$80 at its end.
  def taught(starts_at = "2026-12-10 10:00")
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t(starts_at), ends_at: t(starts_at) + 1.hour)
    Payments::PlaceHold.new(lesson, now: Time.current).call
    travel_to lesson.ends_at + 1.minute
    CardChargesJob.perform_now
    travel 1.minute
    lesson.reload
  end

  test "a month with nothing is all 0" do
    assert_equal [ {}, {}, {} ], read
  end

  test "a lesson of S$80: the fee, Airwallex's cost, and the coach's money; the next month still holds it" do
    taught
    assert_equal [ { fees: 388, airwallex_cost: -314 }, { paid_in: 8000, moved_cost: -314 }, { coaches: 7612 } ], read
    assert_equal [ 74, 7686, 7612 ], figures.then { [ _1.own_cents, _1.moved_cents, _1.held_cents ] }
    travel_to t("2027-01-05 10:00")
    assert_equal [ {}, {}, { coaches: 7612 } ], read("2027-01")
  end

  test "S$40 sent back in the next month waits until Airwallex has it, and comes off the coach" do
    lesson = taught("2026-12-31 10:00")
    dispute = Disagreements::Write.new(lesson, user: sarah, side: "student", text: "Half the time.", now: Time.current).call
    travel_to t("2027-01-01 09:00")
    Disagreements::Decide.new(dispute, choice: "refunded-30", decision: "Yes.", by: staff, now: Time.current).call
    travel 1.minute
    assert_equal [ {}, {}, { coaches: 3612, waiting: 4000 } ], read("2027-01")
    CardRefundsJob.perform_now
    travel 1.minute
    assert_equal [ {}, { refunded: -4000 }, { coaches: 3612 } ], read("2027-01")
    # It fails: the money is back at Airwallex, and still the student's.
    @bank.refund_becomes(@bank.refunds.keys.sole, "FAILED")
    CardRefundsJob.perform_now
    travel 1.minute
    assert_equal [ {}, {}, { coaches: 3612, waiting: 4000 } ], read("2027-01")
    assert_equal({ coaches: 7612 }, read("2026-12").last)
  end

  test "the bank takes S$80 in one month and gives it back in the next" do
    payment = taught("2026-12-30 10:00").card_payments.sole
    bank = ->(status) do
      @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: status, amount_cents: 8000)
      Payments::Chargeback.new("dst_1", now: Time.current).call
      travel 1.minute
    end
    bank.("REQUIRES_RESPONSE")
    assert_equal [ { fees: 388, airwallex_cost: -314 }, { paid_in: 8000, disputed: -8000, moved_cost: -314 }, { coaches: -388 } ], read
    travel_to t("2027-01-20 10:00")
    bank.("WON")
    assert_equal [ {}, { disputed: 8000 }, { coaches: 7612 } ], read("2027-01")
    assert_equal({ coaches: -388 }, read("2026-12").last)
  end

  test "HiCoach pays the coach for a student who hasn't paid, and has it back when they pay by PayNow" do
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    @bank.decline_with = "do_not_honor"
    travel_to lesson.ends_at + 1.minute
    CardChargesJob.perform_now
    Payments::Unpaid.cover(lesson.reload.unpaid_charge, by: staff, now: Time.current)
    travel 1.minute
    assert_equal [ { covered: -7612 }, {}, { coaches: 7612 } ], read
    Payments::Unpaid.mark_paid(lesson.unpaid_charge, to: "hicoach", by: staff, now: Time.current)
    travel 1.minute
    assert_equal [ { fees: 388 }, {}, { coaches: 7612 } ], read
    assert_equal 8000, figures.outside_cents

    # The file alone adds up: what came in, also outside Airwallex, is what HiCoach earned and what it holds.
    earned, moved, held, outside = file.group_by { _1[1] }.values.map { |rows| rows.sum { (_1[3].to_d * 100).to_i } }
    assert_equal [ figures.own_cents, figures.moved_cents, figures.held_cents, 8000 ], [ earned, moved, held, outside ]
    assert_equal moved + outside, earned + held
  end

  # S$350 paid per lesson, 5 hours, by card. 3.6% of it, S$0.50 and S$0.50 an hour are HiCoach's: S$66.88 an hour is the coach's.
  def five_hours
    package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 5, price_cents: 35_000, expiry_weeks: 20, payout: "per_lesson")
    purchase = PackagePurchase.create!(package: package, coach_profile: daniel, sport: sports(:tennis), payer: sarah, hours: 5, price_cents: 35_000, charged_cents: 35_000,
                                       expiry_weeks: 20, payout: "per_lesson", status: "paid", paid_at: Time.current, intent_id: "int_package")
    purchase.create_credit_batch!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "package", minutes: 300, added_at: Time.current, expires_on: Date.new(2027, 4, 1))
    purchase
  end

  test "a package paid per lesson: its fee at once, and the coach's part is unused credit until a lesson uses it" do
    five_hours
    travel 1.minute
    # 3.6% of S$350, S$0.50 and S$0.50 an hour.
    fees, cost = 1260 + 50 + 250, 1155 + 50
    assert_equal [ { fees: fees, airwallex_cost: -cost }, { paid_in: 35_000, moved_cost: -cost }, { credit: 35_000 - fees } ], read
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    Credits::Settle.new(lesson, now: Time.current).call
    travel_to lesson.ends_at + 1.minute
    lesson.update!(status: "completed")
    Credits::Settle.new(lesson, now: Time.current).call
    travel 1.minute
    hour = (35_000 - fees) / 5
    assert_equal({ coaches: hour, credit: 35_000 - fees - hour }, read.last)
  end

  # S$40 to go back to the student of a lesson of S$80, off the coach, that Airwallex didn't send.
  def failed_refund(payment)
    CoachEarning.create!(coach_profile: daniel, lesson: payment.lesson, source: "refund", amount_cents: -4000, earned_at: Time.current)
    payment.card_refunds.create!(amount_cents: 4000, status: "failed", failure_reason: "no").tap { travel 1.minute }
  end

  def settle_by_hand(refund, hicoach_paid_cents: refund.amount_cents)
    refund.update!(settled_at: Time.current, settled_by: staff, settled_note: "Sent in the web app", hicoach_paid_cents: hicoach_paid_cents)
    travel 1.minute
  end

  # The bank takes all S$80: only S$40 of it is left to come off the coach.
  def bank_takes(payment)
    @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "LOST", amount_cents: 8000)
    Payments::Chargeback.new("dst_1", now: Time.current).call
    travel 1.minute
  end

  test "a refund staff settled by hand counts as sent back, and HiCoach bears it when the bank takes the payment after that" do
    refund = failed_refund(payment = taught.card_payments.sole)
    assert_equal({ coaches: 3612, waiting: 4000 }, read.last)
    settle_by_hand(refund)
    assert_equal [ { paid_in: 8000, by_hand: -4000, moved_cost: -314 }, { coaches: 3612 } ], read.last(2)
    bank_takes(payment)
    assert_equal [ { fees: 388, airwallex_cost: -314, borne: -4000 }, { paid_in: 8000, by_hand: -4000, disputed: -8000, moved_cost: -314 }, { coaches: -388 } ], read
  end

  test "a refund the bank had given back before staff settled it doesn't count as sent by hand" do
    refund = failed_refund(payment = taught.card_payments.sole)
    bank_takes(payment)
    settle_by_hand(refund, hicoach_paid_cents: 0)
    assert_equal [ { fees: 388, airwallex_cost: -314 }, { paid_in: 8000, disputed: -8000, moved_cost: -314 }, { coaches: -388 } ], read
  end

  # S$80 taken at the bank's approval, for a lesson that is still ahead.
  def taken_early(starts_at, **where)
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t(starts_at), ends_at: t(starts_at) + 1.hour, **where)
    intent = Payments::Approval.new(lesson, sarah, now: Time.current).start.fetch(:intent_id)
    @bank.approve(intent, issuer_country: "SG")
    @bank.intent_becomes(intent, "SUCCEEDED")
    @bank.captured << [ intent, 9000 ]
    Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: Time.current).call
    travel 1.minute
    lesson.reload
  end

  test "a S$10 distance charge that goes back to the card by itself waits only until it is sent (M126)" do
    lesson = taken_early("2026-12-12 10:00", surcharge_cents: 1000)
    assert_equal [ {}, { paid_in: 9000, moved_cost: -347 }, { waiting: 9000 } ], read.then { |own, *rest| [ own.except(:airwallex_cost), *rest ] }
    Lessons::CancelByStudent.new(sarah, lesson, scope: "this_lesson", now: Time.current).call
    travel 1.minute
    assert_equal({ credit: 7612, waiting: 1000 }, read.last)
    CardRefundsJob.perform_now
    travel 1.minute
    assert_equal [ { paid_in: 9000, refunded: -1000, moved_cost: -347 }, { credit: 7612 } ], read.last(2)
  end

  test "S$80 that HiCoach gives back itself, long after the lesson, is HiCoach's to bear and not a student who hasn't paid (M124)" do
    payment = taught.card_payments.sole
    payment.card_refunds.create!(amount_cents: 8000)
    travel 1.minute
    assert_equal [ { fees: 388, airwallex_cost: -314, borne: -8000 }, { paid_in: 8000, moved_cost: -314 }, { coaches: 7612, waiting: 8000 } ], read
    # What HiCoach made up to a coach of a refund that was too much is HiCoach's as well (M140).
    CoachEarning.create!(coach_profile: daniel, lesson: payment.lesson, source: "refund_made_up", amount_cents: 500, earned_at: Time.current)
    travel 1.minute
    assert_equal(-8500, read.first[:borne])
  end

  test "S$80 taken early for a class that costs S$50: the fee is on S$50, and S$30 goes back to the card (M141)" do
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-12T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2,
               min_students: 1, title: "Clinic", rates: [ { students: 1, hourly_rate_cents: 8000 }, { students: 2, hourly_rate_cents: 5000 } ] }
    group_class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: Time.current).call
    place = group_class.places.create!(learner: learners(:sarah_koh), payer: sarah, status: "confirmed")
    intent = Payments::ClassApproval.new(place, sarah, now: Time.current).start.fetch(:intent_id)
    @bank.approve(intent)
    @bank.intent_becomes(intent, "SUCCEEDED")
    2.times { Payments::Sync.new(place.card_payments.sole, now: Time.current).call }
    travel 1.minute
    assert_equal({ waiting: 8000 }, read.last)
    # A second student, who joined before payments were on.
    group_class.places.create!(learner: learners(:chloe), payer: users(:lisa), status: "confirmed")
    travel_to group_class.ends_at + 1.minute
    ClassPaymentsJob.perform_now
    travel 1.minute
    assert_equal [ { fees: 280, airwallex_cost: -314 }, { paid_in: 8000, moved_cost: -314 }, { coaches: 4720, waiting: 3000 } ], read
  end

  # M242: Sarah's card was charged early for a link anybody can accept, Daniel moves the lesson 12 km away, and Lisa accepts it.
  # S$110 is S$4.96 for HiCoach and S$105.04 for the coach, and Airwallex keeps S$4.13 of it. Sarah's S$80 is an hour of credit.
  test "somebody else accepts a moved lesson link: their S$110, or S$80 when the coach doesn't charge the distance, counts beside the money that waited" do
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    daniel.update!(trips_start_from: "1 Home Rd", trips_start_place: Place.create!(google_place_id: "ChIJhome00", address: "1 Home Rd, Singapore"),
                   surcharge_tiers: [ { "km" => 10, "cents" => 3000 } ])
    { true => [ { fees: 388 + 496, airwallex_cost: -314 - 413 }, { paid_in: 19_000, moved_cost: -314 - 413 }, { coaches: 10_504, credit: 7612 } ],
      false => [ { fees: 388 + 388, airwallex_cost: -314 - 314 }, { paid_in: 16_000, moved_cost: -314 - 314 }, { coaches: 7612, credit: 7612 } ] }.each do |charge, expected|
      ActiveRecord::Base.transaction do
        travel_to t("2026-12-08 10:00")
        link = moved_after_payment(charge: charge)
        assert_equal [ { airwallex_cost: -314 }, { paid_in: 8000, moved_cost: -314 }, { waiting: 8000 } ], read
        give_card(users(:lisa))
        shown = LessonLinks::Page.new(link, users(:lisa), now: Time.current).shown_cents
        assert_equal :confirmed, LessonLinks::Confirm.new(link, users(:lisa), now: Time.current, learner_name: "Lisa Moh", shown_cents: shown).call.status
        travel_to link.first_lesson.reload.ends_at + 1.minute
        [ CardHoldsJob, CardChargesJob ].each(&:perform_now)
        travel 1.minute
        assert_equal expected, read
        assert figures.right?
        raise ActiveRecord::Rollback
      end
    end
  end

  # A link for a new student whose S$80 Airwallex took from Sarah's card, and which Daniel then moved.
  def moved_after_payment(charge:)
    link = LessonLinks::Create.new(daniel, ActionController::Parameters.new(student: { new: true }, starts_at: t("2026-12-14 10:00").iso8601, duration_minutes: 60,
                                                                            place_chosen_by: "student", court_booker: "student", title: "First lesson"), now: Time.current).call
    intent = Payments::Approval.new(link.first_lesson, sarah, now: Time.current).start.fetch(:intent_id)
    @bank.approve(intent, issuer_country: "SG")
    @bank.intent_becomes(intent, "SUCCEEDED")
    Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: Time.current).call
    travel 1.minute
    farrer = Place.create!(google_place_id: "ChIJfarrer02", address: "Rutland Rd, Singapore")
    move = ActionController::Parameters.new(location_name: "Farrer Park Tennis Centre", place_id: farrer.id, scope: "this_lesson", charge_distance: charge)
    with_places do
      with_trips do |trips|
        trips.default = 12_000
        Lessons::EditDetails.new(daniel, link.first_lesson.reload, move, now: Time.current).call
      end
    end
    LessonLink.find(link.id)
  end

  test "a removed coach's credit that was paid as expired goes back to the student, off the coach" do
    purchase = five_hours
    earn = ->(source, cents) { CoachEarning.create!(coach_profile: daniel, package_purchase: purchase, source: source, amount_cents: cents, earned_at: Time.current) }
    earn.("package_credit_expired", 6688)
    travel 1.minute
    assert_equal({ coaches: 6688, credit: 26_752 }, read.last)
    earn.("package_paid_back", -6688)
    purchase.card_refunds.create!(amount_cents: 6688)
    travel 1.minute
    assert_equal({ credit: 26_752, waiting: 6688 }, read.last)
  end

  test "S$30 given back for used credit of a coach who has left is off the coach, and leaves the unused credit as it was (M175)" do
    purchase = five_hours
    CoachEarning.create!(coach_profile: daniel, package_purchase: purchase, source: "package_credit_used", amount_cents: 6688, earned_at: Time.current)
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-07 10:00"), ends_at: t("2026-12-07 11:00"))
    decided = Disagreement.create!(lesson: lesson, opened_by: sarah, side: "student", opened_at: Time.current, reason: "Half the time.")
    purchase.card_refunds.create!(amount_cents: 3000, disagreement: decided)
    CoachEarning.create!(coach_profile: daniel, package_purchase: purchase, source: "refund", amount_cents: -3000, earned_at: Time.current)
    travel 1.minute
    assert_equal({ coaches: 3688, credit: 26_752, waiting: 3000 }, read.last)
    assert_nil read.first[:borne]
  end

  test "S$30 refunded at Airwallex for the bank's question counts once staff record it, and comes off the coach" do
    payment = taught.card_payments.sole
    @bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "RFI", status: "ACCEPTED", amount_cents: 3000)
    Payments::Chargeback.new("dst_1", now: Time.current).call
    @bank.refund_in_web_app(payment.intent_id, 3000)
    refund = Payments::Chargeback.new("dst_1", now: Time.current).refunds_to_record(by: staff).sole.refund
    Payments::Chargeback.new("dst_1", now: Time.current).record_refund([ refund.id ], by: staff)
    travel 1.minute
    assert_equal [ { fees: 388, airwallex_cost: -314 }, { paid_in: 8000, by_hand: -3000, moved_cost: -314 }, { coaches: 4612 } ], read
  end

  test "HiCoach's own promo code costs HiCoach what the coach is paid for it" do
    lesson = taught
    CoachEarning.create!(coach_profile: daniel, lesson: lesson, source: "promo_code", amount_cents: 1000, earned_at: Time.current)
    travel 1.minute
    assert_equal [ { fees: 388, airwallex_cost: -314, promo_codes: -1000 }, { paid_in: 8000, moved_cost: -314 }, { coaches: 8612 } ], read
  end

  # A lesson of S$80 with half of it refunded, one the bank took back, and a payout: each line of theirs in turn is lost.
  test "a line that is missing shows in red, not as parts that agree, and is there again the next morning" do
    lesson = taught
    lesson.card_payments.sole.card_refunds.create!(amount_cents: 4000, status: "sent", airwallex_id: "rfd_1")
    disputed = taught("2026-12-11 10:00").card_payments.sole
    @bank.dispute_becomes("dst_1", intent_id: disputed.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 8000)
    Payments::Chargeback.new("dst_1", now: Time.current).call
    withdrawal = Withdrawal.create!(coach_profile: daniel, amount_cents: 1000, status: "sending", requested_at: Time.current, paid_on: Date.new(2026, 12, 13))
    Payout.create!(withdrawal: withdrawal, amount_cents: 1000, status: "sent", airwallex_id: "pay_1", staff: staff, recipient_id: "ben_1", bank: "dbs", last4: "4321", request_id: "req_1")
    travel 1.minute
    assert_empty MoneyMove.missing
    before = figures.parts

    { "taken" => 160, "refunded" => 40, "disputed" => 80, "paid_out" => 10 }.each do |kind, dollars|
      MoneyMove.where(kind: kind).delete_all
      assert_equal 0, figures.unexplained_cents, "why the parts alone can't tell"
      assert_match(/\AS\$#{dollars} that moved isn't counted yet/, figures.warnings.sole)
      assert_equal "Don't use yet", file.last.second
      BooksJob.perform_now
      travel 1.minute
      assert_equal [ [], before ], [ figures.warnings, figures.parts ], kind
    end
  end

  test "S$10 left over, whose refund staff settled: its missing line shows and comes back, also when it was settled twice" do
    refund = taught.card_payments.sole.card_refunds.create!(amount_cents: 1000, status: "failed", failure_reason: "no")
    LeftOverPayment.create!(card_payment: refund.card_payment, amount_cents: 1000, why: LeftOverPayment::ONLY_HELD, card_refund: refund)
    settle = ->(cents) { refund.update!(settled_at: Time.current, settled_by: staff, settled_note: "By PayNow", hicoach_paid_cents: cents) }
    settle.call(1000)
    MoneyMove.where(kind: "by_hand").delete_all
    assert_equal [ [ refund.id, 1000 ] ], MoneyMove.missing.map { [ _1.id, _1.cents ] }
    BooksJob.perform_now
    assert_equal [ [], [ 1000 ] ], [ MoneyMove.missing, MoneyMove.where(kind: "by_hand").pluck(:cents) ]

    # S$4 of it is hers after all, and staff give her that too: S$14 went, and the refund says S$4.
    refund.reload.list_again(400)
    settle.call(400)
    assert_empty MoneyMove.add_missing
    assert_equal [ 400, 1000 ], MoneyMove.where(kind: "by_hand").pluck(:cents).sort
  end

  test "a line that can't be saved doesn't stop the charge: the card is charged once, and the line is added the next morning" do
    broken = ->(*) { MoneyMove.connection.execute("SELECT 1 / 0") }
    lesson = nil
    reported = capture_error_reports(ActiveRecord::StatementInvalid) { MoneyMove.stub(:took, broken) { lesson = taught } }
    assert_equal [ "completed", [ [ "charged", 8000 ] ] ], [ lesson.status, lesson.card_payments.pluck(:status, :charged_cents) ]
    assert_equal [ [ lesson.card_payments.sole.intent_id, 8000 ] ], @bank.captured
    assert_equal 7612, CoachEarning.where(lesson: lesson).sum(:amount_cents)
    assert_equal "CardPayment #{lesson.card_payments.sole.id}", reported.first.context[:month_line_missing]
    assert_match(/\AS\$80 that moved isn't counted yet/, figures.warnings.sole)

    BooksJob.perform_now
    assert_empty figures.warnings
    assert_equal({ paid_in: 8000, moved_cost: -314 }, read.second)
  end

  test "the file has one figure a row, and a figure taken off isn't in it" do
    taught
    travel_to t("2027-01-05 10:00")
    assert figures.to_csv.start_with?("\uFEFF\"Month\",\"Part\",\"Figure\",\"S$\",\"Note\"\r\n")
    rows = file
    assert_includes rows.map { _1.first(4) }, [ "2026-12", "What HiCoach earned", "Fees HiCoach earned", "3.88" ]
    assert_includes rows.map { _1.first(4) }, [ "2026-12", "Held for others at the month's end", "Coaches' money", "76.12" ]
    figures.then do |it|
      it.own.map! { _1.key == "promo_codes" ? _1.with(shown: false) : _1 }
      assert_not_includes it.to_csv, "promo codes"
      assert_equal 74, it.own_cents
    end
  end
end
