require "test_helper"

# Airwallex's list of what moved against HiCoach's records, a day at a time (BooksJob, Payments::CompareBooks).
class BooksJobTest < ActiveSupport::TestCase
  def sarah = users(:sarah_koh)

  # Sarah's lesson on Tue 15 Dec is paid for at 11:02, S$80. Its day is compared on the morning of Thu 17 Dec.
  setup do
    travel_to t("2026-12-15 11:02")
    @bank = Payments.gateway = Payments::Fake.new
    give_card(sarah)
    @lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
    Payments::PlaceHold.new(@lesson, now: t("2026-12-12 10:00")).call
    @payment = Payments::Charge.new(@lesson, now: Time.current).call
    JobRun.finished!(BooksJob::DAYS, at: t("2026-12-15 00:00"))
    # The fees were looked at a moment ago, unless a test says otherwise.
    JobRun.finished!(BooksJob::FEES, at: t("2026-12-15 00:00"))
  end
  teardown { Payments.gateway = nil }

  # S$80 at 3.3% + S$0.50 is a fee of S$3.14.
  def line(id = @payment.intent_id, type: "PAYMENT", cents: 8000, fee: 314, currency: "SGD", at: t("2026-12-15 11:02"))
    Payments::Transaction.new(source_id: id, type: type, amount_cents: cents, fee_cents: fee, currency: currency, at: at)
  end

  def airwallex_has(*lines) = @bank.transactions = lines
  def on(day) = travel_to(t("2026-12-#{day} 09:43"))
  def quiet = assert_no_error_reported { BooksJob.perform_now }

  # The sentences staff read, without "Airwallex and HiCoach differ, <days>:".
  def told = assert_error_reported(BooksJob::Differ) { BooksJob.perform_now }.error.message.split(": ", 2).last

  def payout(status: "paid", paid_at: t("2026-12-15 15:00"))
    withdrawal = Withdrawal.create!(coach_profile: coach_profiles(:daniel), amount_cents: 10_000, status: "sending",
                                    requested_at: 1.day.ago, paid_on: Date.current)
    withdrawal.payouts.create!(staff: users(:nina), amount_cents: 10_000, recipient_id: "ben_1", bank: "dbs", last4: "4321",
                               request_id: "p-1", airwallex_id: "tfr_1", status: status, paid_at: paid_at)
  end

  test "when all is equal nobody is told, and the day isn't looked at again" do
    refund = @payment.card_refunds.create!(amount_cents: 3000, status: "done", airwallex_id: "rfd_1")
    payout
    airwallex_has line, line(refund.airwallex_id, type: "REFUND", cents: -3000, fee: 0), line("tfr_1", type: "PAYOUT", cents: -10_000, fee: 0)
    on 17
    quiet
    airwallex_has
    quiet
  end

  test "the day isn't compared before it has been over for a day" do
    airwallex_has line(cents: 1)
    on 16
    quiet
    on 17
    told
  end

  # The night of the move (docs/deploy/cutover.md, "The first 24 hours"): HiCoach forgets its test payments, Airwallex doesn't.
  test "once v2 was emptied on Tue 15 Dec, the first three mornings each name what moved that night and the two days before" do
    JobRun.delete_all
    CardPayment.delete_all
    airwallex_has(*{ "int_11" => 11, "int_13" => 13, "int_14" => 14, "int_15" => 15 }.map { |id, day| line(id, at: t("2026-12-#{day} 01:30")) })
    [ 15, 16, 17 ].zip(%w[int_13 int_14 int_15]).each do |morning, id|
      on morning
      assert_equal "Airwallex has a payment of S$80.00 that HiCoach doesn't have like that (#{id})", told
    end
    on 18
    quiet
  end

  test "one cent less is told, once" do
    airwallex_has line(cents: 7999)
    on 17
    assert_equal "A card or PayNow payment is S$80.00 in HiCoach and S$79.99 at Airwallex (#{@payment.intent_id})", told
    quiet
    on 18
    quiet
  end

  test "a payment taken twice, and one in another currency, are told" do
    airwallex_has line, line
    on 17
    assert_includes told, "is S$80.00 in HiCoach and S$80.00 and S$80.00 at Airwallex"

    JobRun.finished!(BooksJob::DAYS, at: t("2026-12-15 00:00"))
    airwallex_has line(currency: "USD")
    assert_includes told, "USD 80.00 at Airwallex"
  end

  def package(intent, **attributes)
    package = Package.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hours: 10, price_cents: 95_500)
    PackagePurchase.create!({ package: package, coach_profile: package.coach_profile, sport: package.sport, payer: sarah, hours: 10, price_cents: 95_500,
                              expiry_weeks: 52, payout: "per_lesson", intent_id: intent }.merge(attributes))
  end

  test "a package is compared at what was taken for it, and paid by PayNow at PayNow's own fee" do
    JobRun.finished!(BooksJob::FEES, at: t("2026-12-09 00:00"))
    package("int_paynow", status: "paid", paid_at: t("2026-12-15 12:00"), charged_cents: 90_000, paynow: true)
    airwallex_has line, line("int_paynow", cents: 90_000, fee: 950)
    on 17
    quiet
  end

  test "a payment taken early, before its lesson, is one of its own day" do
    other = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-25 10:00"), ends_at: t("2026-12-25 11:00"))
    CardPayment.create!(payer: sarah, payment_card: sarah.payment_cards.first, lesson: other, amount_cents: 8000, charged_cents: 6000, status: "held",
                        intent_id: "int_early", held_at: Time.current, taken_early_at: Time.current)
    airwallex_has line, line("int_early", cents: 6000)
    on 17
    quiet
  end

  test "what HiCoach knows of without counting it done isn't told: a refund and a payout on their way, a payment sent back at once, a dispute" do
    @payment.card_refunds.create!(amount_cents: 3000, status: "sent", airwallex_id: "rfd_1")
    payout(status: "sent", paid_at: nil)
    package("int_refused", status: "failed").card_refunds.create!(amount_cents: 95_500, status: "sent", airwallex_id: "rfd_2")
    CardDispute.create!(card_payment: @payment, airwallex_id: "dst_1", stage: "DISPUTE", status: "LOST", amount_cents: 8000, opened_at: Time.current)
    known = ->(refund, transfer) do
      [ line, line("int_refused", cents: 95_500), line("rfd_2", type: "REFUND", cents: -95_500), line("rfd_1", type: "REFUND", cents: -refund),
        line("tfr_1", type: "PAYOUT", cents: -transfer), line("dst_1", type: "DISPUTE_LOST", cents: -8000) ]
    end
    airwallex_has(*known[3000, 10_000])
    on 17
    quiet

    JobRun.finished!(BooksJob::DAYS, at: t("2026-12-15 00:00"))
    airwallex_has(*known[3500, 10_100], line("dst_9", type: "DISPUTE_LOST", cents: -4000))
    said = told
    [ "a refund of S$35.00", "a payout of S$101.00", "a dispute lost of S$40.00" ].each { assert_includes said, "Airwallex has #{_1} that HiCoach doesn't have" }
    assert_equal 3, said.scan("Airwallex has").size
  end

  test "the attempt's id on the line is as good as the payment's" do
    @bank.attempts = { @payment.intent_id => "att_1" }
    airwallex_has line("att_1")
    on 17
    quiet
  end

  test "money that was taken and paid for nothing is known: staff have it on the Unpaid page" do
    stray = CardPayment.create!(payer: sarah, payment_card: sarah.payment_cards.first, lesson: @lesson, amount_cents: 6000, status: "failed", intent_id: "int_stray")
    LeftOverPayment.create!(card_payment: stray, amount_cents: 6000, why: "it was only to be held")
    airwallex_has line, line("int_stray", cents: 6000, fee: 248)
    on 17
    quiet
  end

  test "money taken early that became credit is one payment, and the distance charge in it isn't a difference" do
    early = CardPayment.create!(payer: sarah, payment_card: sarah.payment_cards.first, lesson: @lesson, amount_cents: 11_000, charged_cents: 11_000,
                                status: "credited", intent_id: "int_early", taken_early_at: Time.current, settled_at: Time.current)
    PackagePurchase.create!(card_payment: early, coach_profile: @lesson.coach_profile, sport: @lesson.sport, payer: sarah, price_cents: 8000,
                            charged_cents: 8000, expiry_weeks: 52, payout: "per_lesson", status: "paid", intent_id: "int_early", paid_at: Time.current)
    LeftOverPayment.create!(card_payment: early, amount_cents: 3000, why: LeftOverPayment::DISTANCE)
    JobRun.where(name: BooksJob::FEES).delete_all
    airwallex_has line, line("int_early", cents: 11_000, fee: 413)
    on 17
    quiet
  end

  test "the number HiCoach asked for a refund or a payout with is as good as Airwallex's id" do
    refund = @payment.card_refunds.create!(amount_cents: 3000, status: "done", airwallex_id: "rfd_1")
    payout
    airwallex_has line, line(refund.request_id, type: "REFUND", cents: 3000), line("p-1", type: "PAYOUT", cents: 10_000)
    on 17
    quiet
  end

  test "a refund the bank refused and staff sent again is known by both tries, twice over too, and only for its own amount" do
    staff = StaffMember.create!(email: "nina@hicoach.app", user: users(:nina), approves_payouts: true).user
    refund = @payment.card_refunds.create!(amount_cents: 3000, status: "failed", airwallex_id: "rfd_1", request_id: "r-1")
    Payments::SendRefund.again!(refund, by: staff)
    refund.update!(status: "failed", airwallex_id: "rfd_2")
    Payments::SendRefund.again!(refund, by: staff)
    refund.update!(status: "done", airwallex_id: "rfd_3")
    tries = %w[r-1 rfd_2].flat_map { [ line(_1, type: "REFUND", cents: -3000, fee: 0), line(_1, type: "REFUND_FAILURE", cents: 3000, fee: 0) ] }
    airwallex_has line, *tries, line("rfd_3", type: "REFUND", cents: -3000, fee: 0)
    on 17
    quiet

    JobRun.finished!(BooksJob::DAYS, at: t("2026-12-15 00:00"))
    airwallex_has line, line("rfd_1", type: "REFUND", cents: -3100, fee: 0), line("rfd_3", type: "REFUND", cents: -3000, fee: 0)
    assert_equal "A refund of S$30.00 failed in HiCoach, and it was sent again. Airwallex's list has S$31.00 that left for it and didn't come back (rfd_1)", told
  end

  test "a refund Airwallex accepted and that came back later is told: HiCoach doesn't ask about it again" do
    @payment.card_refunds.create!(amount_cents: 3000, status: "done", airwallex_id: "rfd_1", request_id: "r-1")
    airwallex_has line, left, came_back("2026-12-16 09:00")
    on 17
    quiet
    on 18
    assert_equal "Airwallex has a refund failure of S$30.00 that HiCoach doesn't have like that (rfd_1)", told
  end

  # S$30 leaves on Tue 15 Dec, and HiCoach hears on the day given that it failed.
  def refund_fails(day)
    travel_to(t("2026-12-#{day} 08:00")) { @payment.card_refunds.create!(amount_cents: 3000, status: "failed", airwallex_id: "rfd_1", request_id: "r-1") }
  end
  def ops = StaffMember.find_or_create_by!(email: "nina@hicoach.app") { _1.user = users(:nina); _1.approves_payouts = true }.user
  def sent_again(refund, day)
    travel_to(t("2026-12-#{day} 09:00")) do
      Payments::SendRefund.again!(refund, by: ops)
      refund.update!(status: "done", airwallex_id: "rfd_2")
    end
  end
  def left(id = "rfd_1", at = "2026-12-15 11:30") = line(id, type: "REFUND", cents: -3000, fee: 0, at: t(at))
  def came_back(at, id = "rfd_1") = line(id, type: "REFUND_FAILURE", cents: 3000, fee: 0, at: t(at))
  def kept(since) = "A refund of S$30.00 failed in HiCoach#{since}. Airwallex's list has S$30.00 that left for it and didn't come back (rfd_1)"

  test "a refund sent again is told, once, when Airwallex paid the first one after all" do
    sent_again(refund_fails(15), 15)
    airwallex_has line, left, left("rfd_2", "2026-12-15 12:00")
    on 17
    assert_equal kept(", and it was sent again"), told
    on 18
    quiet
  end

  test "a refund that failed and wasn't sent again is told, once, when Airwallex paid it after all, also when staff settled it by hand" do
    refund = refund_fails(15)
    airwallex_has line, left
    on 17
    assert_equal kept(""), told
    Payments::SendRefund.by_hand!(refund, note: "Paid by PayNow", hicoach_paid_cents: refund.amount_cents, by: ops, now: Time.current)
    [ 18, 19 ].each { |day| on(day) && quiet }

    JobRun.finished!(BooksJob::DAYS, at: t("2026-12-15 00:00"))
    on 17
    assert_equal kept(", and it was settled by hand"), told
  end

  test "a refund that failed the next day and came back is known, sent again or not, also when the list says so late, by either id" do
    refund = refund_fails(16)
    airwallex_has line, left
    on 17
    quiet
    sent_again(refund, 17)
    %w[rfd_1 r-1].each do |id|
      JobRun.finished!(BooksJob::DAYS, at: t("2026-12-16 00:00"))
      airwallex_has line, left, came_back("2026-12-16 08:00", id), left("rfd_2", "2026-12-17 09:00")
      on 19
      quiet
    end
  end

  test "a refund that failed days after it left is told when it never came back" do
    airwallex_has line, left
    refund = @payment.card_refunds.create!(amount_cents: 3000, status: "sent", airwallex_id: "rfd_1")
    on 17
    quiet
    refund.update!(status: "failed")
    on 18
    quiet
    on 19
    assert_equal kept(""), told
  end

  test "a refund that came back and was then paid after all is told" do
    sent_again(refund_fails(15), 15)
    airwallex_has line, left, came_back("2026-12-15 12:00"), left("rfd_2", "2026-12-15 12:30"), left("rfd_1", "2026-12-18 10:00")
    on 17
    quiet
    on 20
    assert_equal kept(", and it was sent again"), told
  end

  test "a list that can't be read is told when three days wait for it, then once a week" do
    JobRun.where(name: BooksJob::DAYS).delete_all
    @bank.down = true
    [ 17, 18 ].each { |day| on(day).then { quiet } }
    on 19
    assert_includes told, "nothing could be compared, as Airwallex's list couldn't be read"
    [ 20, 25 ].each { |day| on(day).then { quiet } }
    on 26
    told
  end

  test "what was done by hand in Airwallex is told: a refund, a transfer, money in" do
    airwallex_has line, line("rfd_9", type: "REFUND", cents: -500), line("tfr_9", type: "PAYOUT", cents: -2500), line("dep_1", type: "DEPOSIT", cents: 100_000)
    on 17
    said = told
    [ "a refund of S$5.00", "a payout of S$25.00", "a deposit of S$1000.00" ].each { assert_includes said, "Airwallex has #{_1} that HiCoach doesn't have" }
  end

  test "of many differences the first 20 are written out, and every refund" do
    airwallex_has line, *(1..22).map { line("dep_#{_1}", type: "DEPOSIT", cents: 100) }, *(1..25).map { line("rfd_9#{_1}", type: "REFUND", cents: -500) }
    on 17
    said = told
    assert_equal 25, said.scan("a refund of S$5.00").size
    assert_match(/\. and 2 more\z/, said)
  end

  # Sarah's payment for a place in a class of Daniel's that ended at 11 am on Tue 15 Dec, S$50.
  def class_payment
    group_class = GroupClass.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), title: "Clinic", capacity: 4, min_students: 1,
                                     starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"), location_name: "Kallang")
    place = group_class.places.create!(learner: learners(:sarah_koh), payer: sarah, status: "confirmed")
    intent = @bank.create_payment(customer_id: sarah.airwallex_customer_id, amount_cents: 5000, order_id: "class-1")
    @bank.approve(intent)
    @bank.capture(intent, 5000)
    CardPayment.create!(group_class_place: place, payer: sarah, payment_card: @payment.payment_card, amount_cents: 5000,
                        charged_cents: 5000, status: "charged", settled_at: Time.current, intent_id: intent)
  end

  # Staff leave the charge as it is, and say HiCoach pays what somebody gave back at Airwallex by hand.
  def settle_by_hand(payment, cents)
    paid_for = payment.lesson ? { lesson: payment.lesson } : { group_class_place: payment.group_class_place }
    disagreement = Disagreement.create!(**paid_for, side: "student", opened_by: sarah, opened_at: Time.current, reason: "It ended early.")
    staff = User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: [ "admin" ], password: "correct-horse")
    StaffMember.create!(email: staff.email, user: staff, approves_payouts: true)
    Disagreements::Decide.new(disagreement, choice: "unchanged", decision: "The photos show it.", by: staff, now: Time.current,
                              by_hand_cents: cents, by_hand_paid_by: "hicoach").call
  end

  { "a lesson" => :itself, "a class place" => :class_payment }.each do |name, which|
    test "a refund made by hand for #{name} is told while nobody has decided who pays it, and not once staff have; another one still is" do
      payment = which == :itself ? @payment : class_payment
      lines = [ line, (line(payment.intent_id, cents: 5000) unless payment == @payment) ].compact
      refund = @bank.refund_in_web_app(payment.intent_id, 2000)
      theirs = line(refund, type: "REFUND", cents: -2000, fee: 0)
      unknown = "Airwallex has a refund of S$20.00 that HiCoach doesn't have like that"
      morning = lambda do |*more|
        JobRun.finished!(BooksJob::DAYS, at: t("2026-12-15 00:00"))
        airwallex_has(*lines, theirs, *more)
        on 17
      end

      morning.call
      assert_equal "#{unknown} (#{refund})", told

      travel_to t("2026-12-15 15:00")
      settle_by_hand(payment, 2000)
      morning.call
      quiet

      morning.call(line("rfd_other", type: "REFUND", cents: -2000, fee: 0))
      assert_equal "#{unknown} (rfd_other)", told
    end
  end

  test "a payout that came back weeks later is told, unless HiCoach knows it failed" do
    payout
    airwallex_has line, line("tfr_1", type: "PAYOUT", cents: -10_000), line("tfr_1", type: "PAYOUT_FAILURE", cents: 10_000, at: t("2026-12-28 12:00"))
    on 17
    quiet
    on 30
    assert_includes told, "a payout failure of S$100.00"

    Payout.sole.update!(status: "failed", failed_at: Time.current)
    JobRun.finished!(BooksJob::DAYS, at: t("2026-12-28 00:00"))
    quiet
  end

  test "one of two payments that isn't in the list is missing" do
    second = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 08:00"), ends_at: t("2026-12-15 09:00"))
    Payments::PlaceHold.new(second, now: t("2026-12-12 10:00")).call
    other = Payments::Charge.new(second, now: Time.current).call
    airwallex_has line
    on 17
    assert_equal "A card or PayNow payment of S$80.00 in HiCoach isn't in Airwallex's list (#{other.intent_id})", told
  end

  test "with no id that is the same it couldn't be compared, which is never called missing, and is told once a week" do
    airwallex_has line("something else")
    on 17
    assert_equal "Card or PayNow payments couldn't be compared: HiCoach has 1, Airwallex's list has 1, and no id is the same", told

    on 18
    JobRun.finished!(BooksJob::DAYS, at: t("2026-12-15 00:00"))
    quiet
    on 24
    JobRun.finished!(BooksJob::DAYS, at: t("2026-12-15 00:00"))
    assert_includes told, "couldn't be compared"
  end

  test "the fees are looked at once a week: another price is told in one sentence, the agreed one isn't" do
    JobRun.finished!(BooksJob::FEES, at: t("2026-12-12 00:00"))
    airwallex_has line(fee: 315)
    on 17
    quiet
    on 20
    assert_includes told, "fee isn't its price on 1 of 1 payments: it kept S$3.15, and its price makes S$3.14"
    on 21
    quiet

    JobRun.finished!(BooksJob::FEES, at: t("2026-12-12 00:00"))
    airwallex_has line(fee: -314)
    on 22
    quiet
  end

  test "fees on lines of their own couldn't be compared, and aren't money nobody knows" do
    JobRun.finished!(BooksJob::FEES, at: t("2026-12-09 00:00"))
    airwallex_has line(fee: 0), line("fee_1", type: "FEE", cents: -314, fee: 0)
    on 17
    assert_equal "Airwallex's fees couldn't be compared: no payment's line has one, and 1 line is for fees alone, S$3.14 in all", told
  end

  test "a day when Airwallex couldn't be reached is taken in by the next run, and with payments off nothing is asked" do
    airwallex_has line(cents: 7999)
    on 17
    @bank.down = true
    quiet
    on 18
    @bank.down = false
    assert_includes told, "S$79.99 at Airwallex"

    Payments.gateway = nil
    on 19
    quiet
  end
end
