require "test_helper"
require "support/paid_pages"
require "support/no_fee_below_zero"

# Lisa and Daniel disagree about whether he came to a group class, by a lesson's steps, times and words (Joshua,
# 9 Dec 2026: "everything else should just follow the same rules as a normal lesson"). What HiCoach decides moves the
# money of that place alone. Three places in Daniel's 1-hour class on Wed 16 Dec, 8:00 am: Marcus, Priya and Lisa's
# Chloe, at S$50 each with 3 in it; Daniel gets S$47.20 of each.
class GroupClasses::DisagreementsTest < ActiveJob::TestCase
  include NoFeeBelowZero

  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def daniel = users(:daniel)
  def lisa = users(:lisa)
  def at(clock) = t("2026-12-16 #{clock}")
  def place(learner = :chloe) = @class.places.find_by!(learner: learners(learner))

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    coach.update!(cancellation_window_hours: 24, cancellation_night_before_minute: nil, weather_step_minutes: 15)
    %i[marcus priya lisa].each { give_card(users(_1)) }
    travel_to(now) { @class = create_class }
  end

  def create_class(**more)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre",
               capacity: 4, min_students: 2, title: "Beginners' clinic",
               rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 }, { students: 4, hourly_rate_cents: 5500 } ] }
    GroupClasses::Create.new(coach, ActionController::Parameters.new(params.merge(more)), now: now).call
  end

  def everyone_joins
    travel_to(now) do
      %i[marcus priya].each { GroupClasses::Join.new(@class, users(_1), now: now, myself: true).call }
      GroupClasses::Join.new(@class, lisa, now: now, child_names: [ "Chloe" ]).call
    end
  end

  def report(on = place, by: lisa, time: at("08:12")) = travel_to(time) { NoShows::Report.new(by, on, now: time).call }
  def answer(agree, on = place, time: at("08:20")) = travel_to(time) { NoShows::Answer.new(on, agree: agree, now: time, by: daniel).call }
  def run_job(time) = travel_to(time) { ClassPaymentsJob.perform_now }

  # The class with Lisa's report answered, and what is due charged at its end.
  def held(agree:)
    everyone_joins
    report
    answer(agree)
    run_job(at("09:01"))
  end

  def write(side, text = "The gate camera shows it.", on: place, by: side == "coach" ? daniel : lisa, time: at("10:00"))
    travel_to(time) { Disagreements::Write.new(on.reload, user: by, side: side, text: text, now: time).call }
  end

  def staff
    @staff ||= User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: [ "admin" ], password: "correct-horse").tap do |user|
      StaffMember.create!(email: user.email, user: user, approves_payouts: true)
    end
  end

  def choices(on = place, time: at("15:00")) = travel_to(time) { Disagreements::Decide.choices(on.reload.disagreement, now: time).to_h(&:reverse) }

  def decide(choice, on: place, time: at("15:00"), by: staff)
    travel_to(time) { Disagreements::Decide.new(on.reload.disagreement, choice: choice, decision: "The camera shows it.", by: by, now: time).call }
  end

  def open?(side, time, on: place) = Disagreements.open?(on.reload, side: side, now: time)
  def after_all(on = place) = Disagreements::ChargeAfterAll.for(GroupClassPlace.find(on.id), now: at("15:00"))
  def refusal(&) = assert_raises(Requests::Refused, &)
  def refused(&) = assert_raises(Admin::Refused, &).message
  def told(kind) = Notification.where(kind: kind).order(:created_at, :id).map { [ _1.user, _1.body ] }
  def page(side, viewer: side == "coach" ? daniel : lisa, on: place, time: at("15:05")) = Disagreements::Page.for(on.reload, side: side, viewer: viewer, now: time)
  # Long after every pending day, so what the wallet holds then is the whole of it.
  def wallet_cents(time = t("2027-01-31 10:00")) = Coach::Wallet.available_cents(coach, time)
  # { learner's first name => what their card was charged }
  def charged = CardPayment.where(status: "charged", group_class_place: @class.places).to_h { [ Copy.first_name(_1.learner.name), _1.charged_cents ] }

  # Marcus's place in a weekly class of Daniel's on Thu 17 Dec, 8:00 am, with December paid for before monthly payments
  # were taken out: S$36 of it is for this class. He has reported it, and Daniel has answered.
  def month_reported(agree:)
    weekly = travel_to(now) do
      create_class(starts_at: "2026-12-17T08:00:00+08:00", repeats: true, min_students: 1, title: nil, rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 } })
    end
    weekly.group_class_series.update!(monthly_price_cents: 18_000)
    travel_to(now) { give_month(weekly.group_class_series, learner: learners(:marcus), payer: users(:marcus), now: now) }
    weekly.places.confirmed.sole.tap do |place|
      report(place, by: users(:marcus), time: t("2026-12-17 08:12"))
      answer(agree, place, time: t("2026-12-17 08:20"))
    end
  end

  # --- When, and by whom ----------------------------------------------------------------------------

  test "Daniel said he was there: either side can report it from the end of the class for 48 hours" do
    everyone_joins
    report
    assert_not open?("student", at("09:30")), "not while the report still waits"
    answer(false)
    %w[student coach].each do |side|
      assert_equal [ false, true, true, false ], [ at("08:59"), at("09:00"), t("2026-12-18 08:59"), t("2026-12-18 09:00") ].map { open?(side, _1) }
    end
  end

  test "Daniel agreed, or never answered: only he can, at once, as for a lesson" do
    everyone_joins
    report
    report(place(:marcus), by: users(:marcus))
    answers = { at("08:21") => -> { answer(true) }, t("2026-12-17 08:00") => -> { travel_to(t("2026-12-17 00:00")) { NoShows::AcceptUnanswered.new(now: Time.current).call } } }
    answers.each do |time, answered|
      ActiveRecord::Base.transaction do
        answered.call
        # One answer settles every report of the class. Each can still be disagreed about by itself.
        %i[chloe marcus].each { |learner| assert_equal([ true, false ], %w[coach student].map { open?(_1, time, on: place(learner)) }, learner) }
        assert_not open?("student", t("2026-12-17 09:30"))
        raise ActiveRecord::Rollback
      end
    end
  end

  test "Daniel said he was there, then agreed to another student's report: nobody pays, so there is nothing for Lisa to disagree about" do
    with_payments do
      everyone_joins
      report
      answer(false)
      report(place(:marcus), by: users(:marcus), time: at("08:30"))
      answer(true, place(:marcus), time: at("08:40"))
      run_job(at("09:01"))
      assert_equal [ {}, false ], [ charged, open?("student", at("09:30")) ]
    end
  end

  test "a class that was cancelled has nothing to disagree about, reported or not" do
    everyone_joins
    report
    answer(false)
    @class.update!(status: "cancelled")
    assert_equal([ false ], [ place, place(:priya) ].product(%w[student coach]).map { |on, side| open?(side, at("09:30"), on: on) }.uniq)
    error = refusal { write("student", on: place(:priya), by: users(:priya)) }
    assert_equal [ "cant_disagree", Copy.refusal("class_cant_disagree") ], [ error.code, error.message ]
  end

  test "each side writes once, both are told, and each reads it in a lesson's words" do
    with_payments do
      held(agree: false)
      write("student", "Nobody was at the court.")
      assert_equal [ daniel ], told("lesson_disagreed").map(&:first)
      assert_equal "Lisa disagrees about Chloe's place in this class. Send your side, then HiCoach decides. Your pay for it waits until then.",
                   page("coach").line
      assert_equal "Daniel is told and can send their side. Then HiCoach decides.", page("student").line
      assert_equal "cant_disagree", refusal { write("student", "Again.") }.code
      write("coach", "I was on court 3.", time: at("11:00"))
      assert_equal [ lisa ], told("lesson_disagreement_answered").map(&:first)
      assert_equal "HiCoach has both sides and decides next.", page("student").line
      assert_equal([ [ "Lisa wrote", "Nobody was at the court." ], [ "You wrote", "I was on court 3." ] ], page("coach").messages.map { [ _1.label, _1.text ] })
      assert_equal "cant_disagree", refusal { write("coach", "And more.") }.code
      assert_equal "Disagreement about Chloe's place", page("student").title
    end
  end

  test "Priya's own place: a sentence that names her says the class, not her place again" do
    priya = users(:priya)
    with_payments do
      everyone_joins
      report(place(:priya), by: priya)
      answer(false, place(:priya))
      CardPayment.where(group_class_place: place(:priya)).update_all(status: "released", settled_at: at("08:30"))
      priya.payment_cards.update_all(status: "replaced")
      run_job(at("09:01"))
      write("student", "Nobody was at the court.", on: place(:priya), by: priya)
      standing = "Priya disagrees about this class. Send your side, then HiCoach decides."
      assert_equal standing, page("coach", on: place(:priya)).line
      assert_equal standing, travel_to(at("10:01")) { Coach::Requests.new(coach).call(now: at("10:01")) }[:class_disagreements].sole[:line]
      travel_to(at("10:02")) { Disagreements.tell_other_side(place(:priya), side: "student", by: priya, kind: "lesson_disagreement_files_added") }
      write("coach", "I was on court 3.", on: place(:priya), time: at("11:00"))
      clinic = "Beginners' clinic on Wed 16 Dec, 8:00 am"
      assert_equal [ [ daniel, "Priya disagrees about #{clinic}. Send your side, then HiCoach decides." ] ], told("lesson_disagreed")
      assert_equal [ [ daniel, "Priya added photos or PDFs about #{clinic}." ] ], told("lesson_disagreement_files_added")
      assert_equal [ [ priya, "Daniel sent their side about your place in #{clinic}. HiCoach has both sides and decides next." ] ], told("lesson_disagreement_answered")
      decide("refunded-60", on: place(:priya))
      assert_equal "HiCoach looked into it. Priya no longer owes S$50 for this class, so you aren't paid that.", page("coach", on: place(:priya)).line
      assert_equal "HiCoach looked into it. You don't owe anything for this class any more.", page("student", viewer: priya, on: place(:priya)).line
    end
  end

  test "it waits in Daniel's Requests until he answers, in a list of its own" do
    with_payments do
      held(agree: false)
      count = Coach::Requests.waiting_count(coach)
      write("student", "Nobody was at the court.")
      requests = travel_to(at("10:01")) { Coach::Requests.new(coach).call(now: at("10:01")) }
      assert_empty requests[:disagreements]
      waiting = requests[:class_disagreements].sole
      assert_equal [ place.id, @class.id, "Chloe", "Nobody was at the court.", "Lisa disagrees about Chloe's place in this class. Send your side, then HiCoach decides." ],
                   [ waiting[:id], waiting[:group_class][:id], waiting[:learner_name], waiting[:text], waiting[:line] ]
      assert_equal count + 1, Coach::Requests.waiting_count(coach)
      write("coach", "I was there.", time: at("10:02"))
      assert_equal count, Coach::Requests.waiting_count(coach)
      assert_empty travel_to(at("10:03")) { Coach::Requests.new(coach).call(now: at("10:03")) }[:class_disagreements]
    end
  end

  test "Daniel disagrees after agreeing: it waits on Lisa's Home, by the class" do
    with_payments do
      held(agree: true)
      write("coach", "I was there from 8.")
      cards = ->(time) { travel_to(time) { Student::App::Home.new(lisa, now: time).call[:waiting_for_you] }.select { _1[:kind] == "group_class" } }
      assert_equal [ @class.id, "waiting_for_you", "Daniel disagrees. Send your side." ], cards.(at("10:01")).sole.values_at(:id, :state, :line)
      write("student", "He wasn't.", time: at("10:05"))
      assert_empty cards.(at("10:06"))
    end
  end

  # --- The student is right -------------------------------------------------------------------------

  test "Lisa is right: her S$50 goes back and comes off Daniel's wallet, and nobody else's money moves" do
    with_payments do |fake|
      before = wallet_cents
      held(agree: false)
      assert_equal({ "Marcus" => 5000, "Priya" => 5000, "Chloe" => 5000 }, charged)
      assert_equal before + (3 * 4720), wallet_cents
      write("student")
      assert_equal "Give back 1 h (all of it): S$50 to Lisa's card", choices["refunded-60"]
      assert_enqueued_with(job: CardRefundsJob) { decide("refunded-60") }
      assert_equal [ [ place.id, 5000 ] ], CardRefund.all.map { [ _1.card_payment.group_class_place_id, _1.amount_cents ] }
      travel_to(at("15:01")) { CardRefundsJob.perform_now }
      assert_equal [ 5000 ], fake.refunds.values.map { _1[:amount_cents] }
      assert_equal before + (3 * 4720) - 5000, wallet_cents

      assert_equal "HiCoach looked into it. S$50 goes back to your card. The bank can take some days to show it.", page("student").line
      assert_equal "HiCoach looked into it. S$50 goes back to Lisa's card and comes off your wallet.", page("coach").line
      assert_equal [ daniel, lisa ].map(&:id).sort, told("lesson_disagreement_decided").map { _1.first.id }.sort
      assert_match(/decided already/, refused { decide("refunded-60") })
      run_job(at("15:10"))
      assert_equal 3, CardPayment.where(status: "charged", group_class_place: @class.places).count
    end
  end

  # Lisa approved S$60, the most the place could cost, and the class ended at S$50 (Payments::Sync).
  test "the bank took S$60 for a S$50 class: staff give back only the S$50 Daniel earned on, and the other S$10 goes back by itself (M226)" do
    with_payments do |airwallex|
      before = wallet_cents
      everyone_joins
      CardPayment.where(group_class_place: place).update_all(status: "released", settled_at: at("07:30"))
      intent = travel_to(at("07:40")) { Payments::ClassApproval.new(place, lisa, now: Time.current).start.fetch(:intent_id) }
      lisa.payment_cards.update_all(status: "replaced")
      report
      answer(false)
      run_job(at("09:01"))
      airwallex.intent_becomes(intent, "SUCCEEDED")
      travel_to(at("09:05")) { Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: Time.current).call }
      assert_equal [ 6000, [ 1000 ] ], [ charged["Chloe"], CardRefund.pluck(:amount_cents) ]
      assert_equal before + (3 * 4720), wallet_cents

      write("student")
      assert_equal [ "Give back 1 h (all of it): S$50 to Lisa's card", "Give back 30 min: S$25 to Lisa's card" ], choices.values_at("refunded-60", "refunded-30")
      decide("refunded-60")
      assert_equal [ 1000, 5000 ], CardRefund.pluck(:amount_cents).sort
      assert_equal [ 5000 ], place.disagreement.refunds.map(&:amount_cents)
      assert_equal before + (3 * 4720) - 5000, wallet_cents
      assert_empty LeftOverPayment.all
      assert_equal "HiCoach looked into it. S$50 goes back to your card. The bank can take some days to show it.", page("student").line
    end
  end

  # Lisa opened her bank's screen for S$60 before the class and hasn't answered it when staff decide. Her payment for it.
  def approval_open_until(choice, agree:)
    everyone_joins
    CardPayment.where(group_class_place: place).update_all(status: "released", settled_at: at("07:30"))
    intent = travel_to(at("07:40")) { Payments::ClassApproval.new(place, lisa, now: Time.current).start.fetch(:intent_id) }
    lisa.payment_cards.update_all(status: "replaced")
    report
    answer(agree)
    run_job(at("09:01"))
    write(agree ? "coach" : "student")
    decide(choice)
    run_job(at("15:05"))
    CardPayment.find_by!(intent_id: intent)
  end

  test "S$60 comes after staff decided for Daniel: S$50 pays for the place, and the S$10 that goes back isn't staff's decision" do
    with_payments do |airwallex|
      payment = approval_open_until("charged", agree: true)
      before = wallet_cents
      # Letting go of it had no answer from Airwallex, so her bank could still take it.
      payment.update!(status: "needs_action", settled_at: nil)
      airwallex.intent_becomes(payment.intent_id, "SUCCEEDED")
      airwallex.captured << [ payment.intent_id, 6000 ]
      travel_to(at("15:10")) { Payments::Sync.new(payment, now: Time.current).call }
      assert_equal before + 4720, wallet_cents
      assert_equal [ 1000, true ], CardRefund.sole.then { [ _1.amount_cents, _1.over_class_cost? ] }
      assert_empty place.disagreement.refunds
      assert_empty LeftOverPayment.all
    end
  end

  test "staff let the S$50 go while her bank's S$60 was still open: that is closed first, so no money comes after" do
    with_payments do
      assert_equal "released", approval_open_until("refunded-60", agree: false).status
      assert_empty CardRefund.all
    end
  end

  test "S$20 given back in Airwallex's web app before staff decide: they are told, and only the other S$30 is sent and comes off Daniel" do
    with_payments do |airwallex|
      held(agree: false)
      before = wallet_cents
      write("student")
      airwallex.refund_in_web_app(CardPayment.find_by!(group_class_place: place, status: "charged").intent_id, 2000)
      seeing = lambda do |cents, choice|
        travel_to(at("15:00")) { Disagreements::Decide.new(place.reload.disagreement, choice: choice, decision: "The camera shows it.", by: staff, now: Time.current, by_hand_cents: cents, by_hand_paid_by: "hicoach").call }
      end
      assert_equal "Nothing is decided yet. S$20 of this payment already went back at Airwallex. Choose again: only the rest is sent.", refused { seeing.(0, "refunded-60") }
      assert_equal [ nil, 0 ], [ place.reload.disagreement.decided_at, CardRefund.count ]
      back = Disagreements::GiveBack.for(place, now: at("15:00"), by_hand_cents: 2000)
      assert_equal [ [ 60, "1 h (all of it): S$30 to Lisa's card" ], 25 ], [ back.choices.first, back.choices.last.first ]
      seeing.(2000, "refunded-60")
      travel_to(at("15:05")) { CardRefundsJob.perform_now }
      assert_equal [ [ 3000, "sent" ] ], CardRefund.pluck(:amount_cents, :status)
      assert_equal before - 3000, wallet_cents
      assert_equal "HiCoach looked into it. S$30 goes back to your card. The bank can take some days to show it. S$20 already went back to your card.", page("student").line
      assert_equal "HiCoach looked into it. S$30 goes back to Lisa's card and comes off your wallet. S$20 already went back to Lisa's card. HiCoach pays it, so nothing comes off your wallet for it.", page("coach").line
      line = Student::PaymentLine.new(place.reload, lisa)
      assert_equal [ "S$50 charged to your card, S$20 went back, S$30 is going back", "S$50, S$20 back, S$30 going back" ], [ line.call, line.short ]
      staff_read = Admin::ClassPlaceMoney.new(place.reload).lines.map { "#{_1.label}: #{_1.value}" }
      assert_equal [ "Charged to the card: S$50", "Given back at Airwallex: S$20, before HiCoach's decision" ], staff_read.first(2)
    end
  end

  # The same S$20 made by hand can be told to HiCoach on two pages: Disagreements (who pays?) and Disputes (record it).
  { "coach" => 2000, "hicoach" => 0 }.each do |paid_by, off|
    test "S$20 went back by hand and staff say the #{paid_by} pays it: that S$20 comes off Daniel once or not at all, and can't be recorded for the bank's enquiry too" do
      with_payments do |airwallex|
        held(agree: false)
        before = wallet_cents
        write("student")
        intent = CardPayment.find_by!(group_class_place: place, status: "charged").intent_id
        enquiry = -> { Payments::Chargeback.new("dst_1", now: Time.current) }
        airwallex.dispute_becomes("dst_1", intent_id: intent, stage: "RFI", status: "ACCEPTED", amount_cents: 5000)
        travel_to(at("12:00")) { enquiry.().call }
        travel_to(at("12:30")) { airwallex.refund_in_web_app(intent, 2000) }
        decided = lambda do |who|
          travel_to(at("15:00")) do
            Disagreements::Decide.new(place.reload.disagreement, choice: "refunded-60", decision: "The camera shows it.", by: staff, now: Time.current, by_hand_cents: 2000, by_hand_paid_by: who).call
          end
        end
        assert_equal "Say who pays the S$20 that already went back at Airwallex.", refused { decided.(nil) }
        decided.(paid_by)
        assert_equal [ 3000, off ], place.reload.disagreement.values_at(:refunded_cents, :by_hand_coach_cents)
        assert_equal before - 3000 - off, wallet_cents
        whose = off.positive? ? "It comes off your wallet." : "HiCoach pays it, so nothing comes off your wallet for it."
        assert_equal "HiCoach looked into it. S$30 goes back to Lisa's card and comes off your wallet. S$20 already went back to Lisa's card. #{whose}", page("coach").line
        # The S$30 fails: the S$20 can't stand in for it either.
        travel_to(at("15:05")) { CardRefundsJob.perform_now }
        assert_equal [ [ 3000, "failed" ] ], CardRefund.pluck(:amount_cents, :status)
        assert_equal "S$20 went back at Airwallex, and staff said who pays it when they decided the disagreement about this class. " \
                     "It isn't recorded again, and HiCoach finds no other refund.", refused { travel_to(at("16:00")) { enquiry.().refunds_to_record(by: staff) } }
        assert_equal before - 3000 - off, wallet_cents
      end
    end
  end

  { "coach" => 2000, "hicoach" => 0 }.each do |paid_by, off|
    test "S$20 went back by hand and the #{paid_by} pays it, then the bank takes the S$50 and HiCoach wins it back: never more than S$50 comes off Daniel, and then what staff said" do
      with_payments do |airwallex|
        held(agree: false)
        before = wallet_cents
        write("student")
        intent = CardPayment.find_by!(group_class_place: place, status: "charged").intent_id
        airwallex.refund_in_web_app(intent, 2000)
        travel_to(at("15:00")) do
          Disagreements::Decide.new(place.reload.disagreement, choice: "unchanged", decision: "He was there.", by: staff, now: Time.current, by_hand_cents: 2000, by_hand_paid_by: paid_by).call
        end
        assert_equal before - off, wallet_cents
        bank = lambda do |status, clock|
          airwallex.dispute_becomes("dst_1", intent_id: intent, stage: "CHARGEBACK", status: status, amount_cents: 5000)
          travel_to(at(clock)) { Payments::Chargeback.new("dst_1", now: Time.current).call }
          wallet_cents
        end
        assert_equal before - 5000, bank.("REQUIRES_RESPONSE", "16:00")
        assert_includes Payments::Chargeback.note(CardDispute.sole), "S$20 of this payment was already refunded to the card, so the student gets S$70 back for the S$50 they paid"
        # Staff's answer stands, as for a lesson (M234).
        assert_equal [ before - off, off ], [ bank.("WON", "17:00"), place.reload.disagreement.by_hand_coach_cents ]
      end
    end
  end

  test "part of it: each minute carries its share, and the distance charge goes back only with all of it" do
    with_payments do
      everyone_joins
      @class.update!(surcharge_cents: 1000)
      report
      answer(false)
      run_job(at("09:01"))
      before = wallet_cents
      write("student")
      money = ->(choice) { choices[choice][/S\$[\d.]+/] }
      assert_equal [ "S$25", Copy.money(charged["Chloe"]) ], [ money.("refunded-30"), money.("refunded-60") ]
      assert_operator charged["Chloe"], :>, 5000
      decide("refunded-30")
      assert_equal [ 30, 2500 ], place.disagreement.values_at(:refunded_minutes, :refunded_cents)
      assert_equal before - 2500, wallet_cents
    end
  end

  test "a part that isn't whole cents goes to the nearest cent, and half a cent up" do
    with_payments do
      held(agree: false)
      write("student")
      assert_equal "Give back 5 min: S$4.17 to Lisa's card", choices["refunded-5"]
      place.card_payments.find_by!(status: "charged").update!(charged_cents: 5010)
      assert_equal "Give back 5 min: S$4.18 to Lisa's card", choices["refunded-5"]
    end
  end

  test "weather stopped it half way: what was played is what can go back" do
    with_payments do
      everyone_joins
      report
      answer(false)
      travel_to(at("08:30")) { GroupClasses::WeatherStop.new(@class, now: at("08:30")).report(stopped_at: at("08:30")) }
      run_job(at("09:01"))
      assert_equal 2500, charged["Chloe"]
      write("student")
      assert_equal "Give back 30 min (all of it): S$25 to Lisa's card", choices["refunded-30"]
      assert_not_includes choices.keys, "refunded-60"
    end
  end

  test "her card said no and she still owes it: she doesn't any more" do
    with_payments do |fake|
      everyone_joins
      report
      answer(false)
      CardPayment.where(group_class_place: place).update_all(status: "released", settled_at: at("08:30"))
      lisa.payment_cards.update_all(status: "replaced")
      run_job(at("09:01"))
      assert_equal 5000, place.unpaid_charge.amount_cents
      write("student")
      assert_equal [ "Leave it as it is", "Give back 1 h (all of it): Lisa no longer owes S$50" ], choices.values
      decide("refunded-60")
      assert_equal UnpaidCharge::NOBODY, place.reload.unpaid_charge.paid_to
      assert_empty fake.refunds
      assert_equal "HiCoach looked into it. You don't owe anything for Chloe's place in this class any more.", page("student").line
    end
  end

  test "HiCoach had paid Daniel for the place she still owes: staff read that it comes off his wallet again, and it does" do
    with_payments do
      everyone_joins
      report
      answer(false)
      CardPayment.where(group_class_place: place).update_all(status: "released", settled_at: at("08:30"))
      lisa.payment_cards.update_all(status: "replaced")
      run_job(at("09:01"))
      before = wallet_cents
      travel_to(at("09:30")) { Payments::Unpaid.cover(place.unpaid_charge, by: staff, now: Time.current) }
      assert_equal before + 4720, wallet_cents
      write("student")
      assert_equal "HiCoach paid Daniel S$47.20 for this class, because Lisa hadn't paid. If Lisa no longer owes it, that comes off Daniel's wallet again.",
                   Disagreements::GiveBack.for(place, now: at("15:00")).cover_note
      decide("refunded-60")
      assert_equal before, wallet_cents
    end
  end

  # --- The coach is right ---------------------------------------------------------------------------

  test "Daniel is right about a report he let run out: Chloe's place is charged after all, and nobody else's" do
    with_payments do
      everyone_joins
      report
      run_job(at("09:01"))
      travel_to(t("2026-12-17 00:00")) { NoShows::AcceptUnanswered.new(now: Time.current).call }
      run_job(t("2026-12-17 00:05"))
      assert_empty charged
      write("coach", time: t("2026-12-17 08:00"))
      time = t("2026-12-17 10:00")
      assert_equal({ "unchanged" => "Leave it as it is", "charged" => "Charge it after all: S$50 to Lisa's card" }, choices(time: time))
      decide("charged", time: time)
      said = "HiCoach looked into it and decided the class went ahead, so Chloe's place is charged in full."
      assert_equal "#{said} You're paid once Lisa's payment goes through.", page("coach", time: time).line
      before = wallet_cents
      2.times { |n| run_job(time + (5 * (n + 1)).minutes) }
      # Marcus and Priya were told that they pay nothing.
      assert_equal({ "Chloe" => 5000 }, charged)
      assert_equal 1, CardPayment.where(status: "charged", group_class_place: @class.places).count
      assert_equal before + 4720, wallet_cents
      assert_equal t("2026-12-17 00:05"), @class.reload.settled_at, "the class was settled before, and stays so"
      assert_equal [ said, said ], [ page("coach", time: time + 6.minutes).line, page("student", time: time + 6.minutes).line ]
    end
  end

  test "decided before the class is charged: its run charges Chloe's place alone, and each screen says what its reader was told" do
    with_payments do
      everyone_joins
      report
      answer(true)
      write("coach", time: at("08:25"))
      decide("charged", time: at("08:40"))
      run_job(at("09:01"))
      assert_equal({ "Chloe" => 5000 }, charged)
      assert @class.reload.settled_at
      assert_equal [ 5000, 0, 0 ], %i[chloe marcus priya].map { GroupClasses::Price.place_cents(place(_1)) }
      lines = ->(user) { GroupClasses::Page.new(GroupClass.find(@class.id), users(user), now: at("09:05")).no_show_lines }
      assert_equal [ [], [ "Daniel didn't show up, so nothing is charged for your place." ] ], [ lines[:lisa], lines[:marcus] ]
      # Daniel's own card of the class doesn't say that he missed it.
      assert_equal "completed", GroupClasses::Card.call(GroupClass.find(@class.id), 3, now: at("09:05"))[:ended]
    end
  end

  # Marcus reports that rain stopped the class at 8:30, and Lisa then that Daniel didn't come.
  def rain_and_missed
    everyone_joins
    travel_to(at("08:32")) { Weather::StudentReport.new(users(:marcus), place(:marcus), stopped_at: at("08:30"), now: Time.current).call }
    report(time: at("08:35"))
  end

  test "rain stopped the class half way, and Daniel agreed that he missed it before he answered that: he is right after all, and only the 30 min played are charged, to Lisa alone (M244)" do
    with_payments do
      rain_and_missed
      answer(true, time: at("08:40"))
      run_job(at("09:01"))
      write("coach")
      assert_equal "Charge it after all: S$25 to Lisa's card, for the 30 min played before weather stopped it", choices["charged"]
      before = wallet_cents
      decide("charged")
      2.times { |n| run_job(at("15:0#{n + 1}")) }
      assert_equal({ "Chloe" => 2500 }, charged)
      assert_equal 2310, wallet_cents - before
      @class.reload
      assert_equal [ 2500, 0, 0 ], %i[chloe marcus priya].map { GroupClasses::Price.place_cents(place(_1)) }
      said = "HiCoach looked into it and decided the class went ahead, so Chloe's place is charged for the time played."
      assert_equal [ said, said ], [ page("coach").line, page("student").line ]
      assert_empty told("class_weather_stopped"), "Marcus and Priya were told that they pay nothing, and that stands"
      lines = GroupClasses::Page.new(GroupClass.find(@class.id), users(:marcus), now: at("15:05")).no_show_lines
      assert_equal [ "Daniel didn't show up, so nothing is charged for your place." ], lines
    end
  end

  test "nobody answered either: the rain counted an hour after the class, and only the time played is charged" do
    with_payments do
      rain_and_missed
      run_job(at("09:01"))
      travel_to(at("10:00")) { Weather::AcceptUnanswered.new(now: Time.current).call }
      travel_to(t("2026-12-17 00:00")) { NoShows::AcceptUnanswered.new(now: Time.current).call }
      run_job(t("2026-12-17 00:05"))
      assert_empty charged
      write("coach", time: t("2026-12-17 08:00"))
      time = t("2026-12-17 10:00")
      assert_equal "Charge it after all: S$25 to Lisa's card", choices(time: time)["charged"]
      decide("charged", time: time)
      run_job(time + 5.minutes)
      assert_equal({ "Chloe" => 2500 }, charged)
    end
  end

  test "decided about two places, each pays for the time played, once" do
    with_payments do
      rain_and_missed
      report(place(:priya), by: users(:priya), time: at("08:36"))
      answer(true, time: at("08:40"))
      write("coach")
      write("coach", on: place(:priya))
      decide("charged")
      assert_equal "Charge it after all: S$25 to Priya's card", choices(place(:priya))["charged"]
      decide("charged", on: place(:priya))
      2.times { |n| run_job(at("15:0#{n + 1}")) }
      assert_equal({ "Chloe" => 2500, "Priya" => 2500 }, charged)
    end
  end

  test "Daniel said no to the rain before the class counted as missed: the whole price" do
    with_payments do
      everyone_joins
      travel_to(at("08:16")) { Weather::StudentReport.new(users(:marcus), place(:marcus), stopped_at: at("08:15"), now: Time.current).call }
      travel_to(at("08:17")) { Weather::AnswerStudentReport.new(place(:marcus), agree: false, now: Time.current, by: daniel).call }
      report(time: at("08:18"))
      answer(true)
      write("coach")
      assert_equal "Charge it after all: S$50 to Lisa's card", choices["charged"]
    end
  end

  test "rain only asked about before the class says nothing of when it stopped: the whole price, and staff read of it" do
    with_payments do
      everyone_joins
      travel_to(at("07:30")) { Weather::StudentReport.new(users(:marcus), place(:marcus), stopped_at: nil, now: Time.current).call }
      report
      answer(true)
      write("coach")
      assert_equal "Charge it after all: S$50 to Lisa's card", choices["charged"]
    end
  end

  test "a month paid ahead gives nothing back for rain, so the place keeps its whole share" do
    with_payments do
      place = month_reported(agree: true)
      StudentWeatherReport.create!(group_class_place: place, reported_by: users(:marcus), stopped_at: t("2026-12-17 08:30"), reported_at: t("2026-12-17 08:15"), status: "closed")
      run_job(t("2026-12-17 09:05"))
      write("coach", on: place, time: t("2026-12-17 10:00"))
      time = t("2026-12-17 11:00")
      assert_equal "Charge it after all: S$36 to Marcus's card", choices(place, time: time)["charged"]
      decide("charged", on: place, time: time)
      run_job(time + 5.minutes)
      assert_equal [ 3600 ], CardPayment.where(group_class_place: place, status: "charged").map(&:charged_cents)
    end
  end

  test "two reports accepted and HiCoach decides for Daniel about Lisa's: Marcus's stands, until that is decided too" do
    with_payments do
      everyone_joins
      report
      report(place(:marcus), by: users(:marcus))
      answer(true)
      run_job(at("09:01"))
      write("coach")
      decide("charged")
      run_job(at("15:05"))
      assert_equal({ "Chloe" => 5000 }, charged)
      assert_equal "missed_by_coach", GroupClasses::Card.call(GroupClass.find(@class.id), 3, now: at("15:06"))[:ended]
      write("coach", on: place(:marcus), time: at("15:10"))
      decide("charged", on: place(:marcus), time: at("15:20"))
      run_job(at("15:25"))
      assert_equal({ "Chloe" => 5000, "Marcus" => 5000 }, charged)
    end
  end

  test "Daniel is right about Chloe, and Priya, who joined before payments were on, saved a card since: Priya isn't charged" do
    PaymentCard.where(user: users(:priya)).delete_all
    users(:priya).update!(airwallex_customer_id: nil)
    everyone_joins
    with_payments do
      report
      answer(true)
      run_job(at("09:01"))
      assert_empty charged
      settled = @class.reload.settled_at
      assert settled
      give_card(users(:priya))
      write("coach")
      decide("charged")
      2.times { |n| run_job(at("15:05") + n * 5.minutes) }
      assert_equal({ "Chloe" => 5000 }, charged)
      assert_nil place(:priya).unpaid_charge
      assert_empty place(:priya).card_payments
      assert_equal settled, @class.reload.settled_at
    end
  end

  test "Daniel is right and Lisa has no card left: she owes it, as for a lesson" do
    with_payments do
      held(agree: true)
      write("coach")
      lisa.payment_cards.update_all(status: "replaced")
      decide("charged")
      run_job(at("15:05"))
      assert_equal 5000, place.unpaid_charge.amount_cents
      assert_empty charged
      # Owed is settled: no later run takes it up again.
      assert_empty GroupClassPlace.to_charge_after_all
      assert_match(/You're paid once Lisa's payment goes through/, page("coach").line)
    end
  end

  test "Daniel said he was there and HiCoach agrees: the place stays charged as it was" do
    with_payments do |fake|
      held(agree: false)
      before = wallet_cents
      write("student")
      assert_not_includes choices.keys, "charged"
      decide("unchanged")
      run_job(at("15:05"))
      assert_equal [ 5000, before, 0 ], [ charged["Chloe"], wallet_cents, fake.refunds.size ]
      assert_equal "HiCoach looked into it and the class stays as it is.", page("student").line
    end
  end

  # --- Nobody answers, and the payout ----------------------------------------------------------------

  test "nobody sends their side: only that place's pay waits, however long, and staff can still decide" do
    with_payments do
      held(agree: false)
      free = wallet_cents
      write("student")
      later = t("2027-01-31 10:00")
      assert_equal free - 4720, wallet_cents(later)
      assert_equal "S$47.20 waits until HiCoach decides about a place in a class.", travel_to(later) { Coach::Wallet.new(coach, now: later).call }[:disagreed_line]
      decide("unchanged", time: later)
      assert_equal free, wallet_cents(later)
    end
  end

  test "the payout already gone: what goes back comes off what Daniel earns next" do
    with_payments do
      held(agree: false)
      write("student")
      # Everything but this place's pay was paid out before the decision.
      coach.coach_earnings.create!(source: "refund", amount_cents: -wallet_cents, earned_at: at("12:00"))
      assert_equal 0, wallet_cents
      decide("refunded-60")
      assert_equal 4720 - 5000, wallet_cents
    end
  end

  # --- A month paid ahead ----------------------------------------------------------------------------

  test "a month paid ahead, Marcus is right: this class's S$36 goes back to the card the month was paid with" do
    with_payments do
      place = month_reported(agree: false)
      run_job(t("2026-12-17 09:05"))
      before = wallet_cents
      write("student", on: place, by: users(:marcus), time: t("2026-12-17 10:00"))
      time = t("2026-12-17 11:00")
      assert_equal [ "Give back 1 h (all of it): S$36 to Marcus's card", "Give back 30 min: S$18 to Marcus's card" ], choices(place, time: time).values_at("refunded-60", "refunded-30")
      spent = -> { travel_to(time) { [ Admin::Students::Page.new(users(:marcus), now: time).spent_cents, PaidPages.moved_cents(users(:marcus)) ] } }
      paid = spent.call
      decide("refunded-60", on: place, time: time)
      assert_equal paid.map { _1 - 3600 }, spent.call, "the month's refund, once"
      assert_equal [ 3600 ], place.paid_month_share.class_month.card_refunds.pluck(:amount_cents)
      assert_equal 1, CardRefund.count
      assert_equal before - 3600, wallet_cents
      assert_equal "HiCoach looked into it. S$36 goes back to your card. The bank can take some days to show it.",
                   page("student", viewer: users(:marcus), on: place, time: time).line
    end
  end

  test "a month paid ahead, Daniel is right before the money went back: it stays with him" do
    with_payments do
      place = month_reported(agree: true)
      time = t("2026-12-17 08:30")
      write("coach", on: place, time: time)
      assert_equal "Charge it after all: Marcus doesn't get S$36 of the month back", choices(place, time: time)["charged"]
      decide("charged", on: place, time: time)
      run_job(t("2026-12-17 09:05"))
      assert_equal "earned", place.reload.paid_month_share.status
      assert_empty CardRefund.all
      assert_empty CardPayment.where(group_class_place: place)
      assert_equal "HiCoach looked into it and decided the class went ahead, so nothing comes back for your place.", page("student", viewer: users(:marcus), on: place).line
    end
  end

  test "a month Lisa paid and a week Tom took back: the month's money for it waits for HiCoach's decision, and the coach's yearly statement still has what she paid" do
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse")
    give_card(tom)
    with_payments do
      weekly = travel_to(now) do
        ParentLinks.accept(ParentLinks.create(lisa, learners(:chloe), now: now), tom, now: now)
        create_class(starts_at: "2026-12-17T08:00:00+08:00", repeats: true, min_students: 1, title: nil, rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 } })
      end
      weekly.group_class_series.update!(monthly_price_cents: 18_000)
      travel_to(now) do
        give_month(weekly.group_class_series, learner: learners(:chloe), payer: lisa, now: now)
        GroupClasses::Leave.new(weekly, lisa, learner_id: learners(:chloe).id, scope: "this_class", now: now).call
        GroupClasses::Join.new(weekly, tom, now: now, child_names: [ "Chloe" ], child_birth_years: []).call
      end
      place = weekly.places.confirmed.sole
      assert_equal tom, place.payer
      report(place, by: tom, time: t("2026-12-17 08:12"))
      answer(false, place, time: t("2026-12-17 08:20"))
      before = wallet_cents
      run_job(t("2026-12-17 09:05"))
      assert_equal 3403, wallet_cents - before
      write("student", on: place, by: tom, time: t("2026-12-17 10:00"))
      assert_equal before, wallet_cents, "not to be withdrawn while HiCoach decides, however long that takes"
      assert_equal 3600, Coach::IncomeStatement.new(coach).send(:paid_for, CoachEarning.find_by!(group_class_place: place))
      decide("refunded-60", on: place, time: t("2026-12-17 11:00"))
      assert_equal [ [ lisa, 3600 ] ], CardRefund.all.map { [ _1.class_month.payer, _1.amount_cents ] }
      assert_equal "Paid monthly, S$36 went back to Lisa's card", Student::PaymentLine.new(place.reload, place.payer).call
      assert_equal [ 3403, -3600 ], CoachEarning.where(group_class_place: place).order(:created_at).pluck(:amount_cents)
    end
  end

  test "a month paid ahead, Daniel is right after the money went back: the same S$36 is charged again, once" do
    with_payments do
      place = month_reported(agree: true)
      run_job(t("2026-12-17 09:05"))
      assert_equal [ 3600 ], CardRefund.pluck(:amount_cents)
      write("coach", on: place, time: t("2026-12-17 10:00"))
      time = t("2026-12-17 11:00")
      assert_equal "Charge it after all: S$36 to Marcus's card", choices(place, time: time)["charged"]
      before = wallet_cents
      decide("charged", on: place, time: time)
      2.times { |n| run_job(time + (5 * (n + 1)).minutes) }
      assert_equal [ 3600 ], CardPayment.where(group_class_place: place, status: "charged").map(&:charged_cents)
      assert_equal before + 3370, wallet_cents
      assert_equal [ 3600 ], CardRefund.pluck(:amount_cents)
    end
  end

  test "a month's refund that failed holds back charging the class after all until staff have settled it by hand" do
    with_payments do |airwallex|
      place = month_reported(agree: true)
      run_job(t("2026-12-17 09:05"))
      airwallex.refuse_refund = true
      travel_to(t("2026-12-17 09:10")) { CardRefundsJob.perform_now }
      write("coach", on: place, time: t("2026-12-17 10:00"))
      time = t("2026-12-17 11:00")
      assert_match(/a refund of it didn't go through/, refused { decide("charged", on: place, time: time) })
      assert_not place.reload.disagreement.decided?

      CardRefund.sole.update!(settled_by: staff, settled_at: time, settled_note: "Refunded in Airwallex.")
      before = wallet_cents
      decide("charged", on: place, time: time)
      run_job(time + 5.minutes)
      assert_equal [ 3600 ], CardPayment.where(group_class_place: place, status: "charged").map(&:charged_cents)
      assert_equal before + 3370, wallet_cents
      assert_equal 1, CardRefund.count
    end
  end

  # --- The bank ---------------------------------------------------------------------------------------

  test "money that goes back to the card already isn't offered again: S$20 of the S$50 does, so S$30 is all there is" do
    with_payments do
      everyone_joins
      report
      answer(false)
      run_job(at("09:01"))
      before = wallet_cents
      CardPayment.find_by!(group_class_place: place, status: "charged").card_refunds.create!(amount_cents: 2000)
      write("student")
      assert_equal [ "Give back 1 h (all of it): S$30 to Lisa's card", "Give back 30 min: S$15 to Lisa's card" ], choices.values_at("refunded-60", "refunded-30")
      decide("refunded-60")
      assert_equal [ 2000, 3000 ], CardRefund.pluck(:amount_cents).sort
      assert_equal before - 3000, wallet_cents
    end
  end

  # --- Too much went back (M265, as M140 for a lesson) -------------------------------------------------

  def make_up(amount, on: place, time: at("15:10"), by: staff)
    travel_to(time) { Disagreements::MakeUp.new(on.reload.disagreement, by: by, now: time).call(amount: amount, reason: "Half was meant.") }
  end

  test "S$50 went back for a place where S$25 was meant: HiCoach makes up the S$25, once, and nobody else's money moves" do
    with_payments do
      held(agree: false)
      before = wallet_cents
      write("student")
      assert_equal "Nothing came off Daniel's wallet for this class, so there is nothing to make up.", refused { make_up("25") }
      decide("refunded-60")
      assert_equal before - 5000, wallet_cents
      assert_equal "S$50 came off Daniel's wallet for this class. Type that much or less.", refused { make_up("50.01") }
      assert_match(/Only staff named to approve payouts/, refused { make_up("25", by: users(:priya)) })

      make_up("25")
      assert_equal before - 2500, wallet_cents
      entry = coach.coach_earnings.find_by!(source: "refund_made_up")
      assert_equal [ 2500, place, nil, "Paid by HiCoach, too much was given back, Chloe" ],
                   [ entry.amount_cents, entry.group_class_place, entry.lesson, Coach::Wallet.new(coach, now: now).title(entry) ]
      assert_equal [ 5000 ], CardRefund.pluck(:amount_cents)
      assert_equal "S$25 was paid to Daniel for this already.", refused { make_up("25") }
      notice = Notification.where(kind: "lesson_paid_later").sole
      assert_equal [ coach.user, "HiCoach has paid you" ], [ notice.user, notice.title ]
      assert_match(/\AToo much was given back for Chloe's place in .+ on .+\. HiCoach has paid you S\$25 for it\.\z/, notice.body)
    end
  end

  test "nothing is made up for a place while its refund failed or the bank has the payment, nor for one a paid month covered" do
    with_payments do
      held(agree: false)
      write("student")
      decide("refunded-60")
      refund = CardRefund.sole
      refund.update!(status: "failed")
      assert_match(/Settle the refund first/, refused { make_up("25") })
      refund.update!(status: "done")
      opened = dispute(refund.card_payment, 5000)
      assert_match(/See Disputes/, refused { make_up("25") })
      opened.destroy!

      monthly = month_reported(agree: false)
      run_job(t("2026-12-17 09:01"))
      write("student", on: monthly, by: users(:marcus), time: t("2026-12-17 10:00"))
      decide("refunded-60", on: monthly, time: t("2026-12-17 15:00"))
      assert_match(/Nothing came off/, refused { make_up("10", on: monthly, time: t("2026-12-17 15:10")) })
      assert_equal 0, CoachEarning.where(source: "refund_made_up").count
    end
  end

  [ false, true ].each do |early|
    test "made up for a place#{' paid early' if early}, then the bank takes money: the coach ends as if the right amount had gone back" do
      with_payments do |airwallex|
        before = wallet_cents
        early ? taken_early(airwallex) : held(agree: false)
        write("student")
        staff
        paid = CardPayment.find_by!(group_class_place: place, status: "charged")
        [ %w[CHARGEBACK REQUIRES_RESPONSE], %w[CHARGEBACK LOST], %w[CHARGEBACK WON] ].product([ paid.charged_cents, 3000, 1000 ]).each do |says, cents|
          left = [ [ "refunded-30", nil ], [ "refunded-60", "25" ] ].map do |choice, made_up|
            ActiveRecord::Base.transaction do
              decide(choice)
              make_up(made_up) if made_up
              bank_says(airwallex, CardPayment.find(paid.id), says, cents, at("16:00"))
              @change = wallet_cents - before
              raise ActiveRecord::Rollback
            end
            @change
          end
          assert_equal left.first, left.last, [ says, cents ].inspect
          # S$47.20 for each of the three, less the S$50 Lisa paid.
          assert_equal(9160, left.last) if says.last == "LOST" && cents == paid.charged_cents
        end
      end
    end
  end

  # M266, as for a lesson.
  [ false, true ].each do |early|
    test "made up for a place#{' paid early' if early}, then the refund fails and is made at Airwallex for the bank's enquiry: the coach has what S$25 back would have left" do
      with_payments do |airwallex|
        before = wallet_cents
        early ? taken_early(airwallex) : held(agree: false)
        write("student")
        staff
        paid = CardPayment.find_by!(group_class_place: place, status: "charged")
        # Not S$50 of the S$60 taken early: the S$10 that the class didn't cost is then still Lisa's in one case and not in the other.
        [ paid.charged_cents, 2000 ].each do |enquiry|
          left = [ [ "refunded-30", nil ], [ "refunded-60", "25" ] ].map do |choice, made_up|
            ActiveRecord::Base.transaction do
              decide(choice)
              travel_to(at("15:05")) { CardRefundsJob.perform_now }
              make_up(made_up) if made_up
              CardRefund.where.not(airwallex_id: nil).each { airwallex.refund_becomes(_1.airwallex_id, "FAILED", failure_reason: "closed") }
              travel_to(at("15:20")) { CardRefundsJob.perform_now }
              bank_says(airwallex, CardPayment.find(paid.id), %w[RFI ACCEPTED], paid.charged_cents, at("16:00"))
              made = travel_to(at("16:30")) { airwallex.refund_in_web_app(paid.intent_id, enquiry) }
              travel_to(at("17:00")) { Payments::Chargeback.new("dst_1", now: Time.current).record_refund([ made ], by: staff) }
              @change = wallet_cents - before
              airwallex.refund_becomes(made, "FAILED") # the stand-in for Airwallex isn't rolled back
              raise ActiveRecord::Rollback
            end
            @change
          end
          assert_equal left.first, left.last, "S$#{enquiry / 100} for the enquiry"
          # S$47.20 for each of the three, less the S$50 that Lisa has.
          assert_equal 9160, left.last if enquiry == paid.charged_cents
        end
      end
    end
  end

  def dispute(payment, cents)
    payment.card_disputes.create!(airwallex_id: "dst_1", stage: "RFI", status: "REQUIRES_RESPONSE", amount_cents: cents, opened_at: at("12:00"))
  end

  def bank_says(airwallex, paid, (stage, status), cents, time)
    travel_to(time) do
      airwallex.dispute_becomes("dst_1", intent_id: paid.intent_id, stage: stage, status: status, amount_cents: cents)
      Payments::Chargeback.new("dst_1", now: Time.current).call
    end
  end

  # Lisa approved S$60 just before the class and her bank took it at once, so it pays for the place (Payments::TakenEarly): S$50 when
  # the class ends, and S$10 goes back. The intent's id.
  def taken_early(airwallex, agree: false)
    everyone_joins
    CardPayment.where(group_class_place: place).update_all(status: "released", settled_at: at("07:30"))
    intent = travel_to(at("07:40")) { Payments::ClassApproval.new(place, lisa, now: Time.current).start.fetch(:intent_id) }
    airwallex.intent_becomes(intent, "SUCCEEDED")
    airwallex.captured << [ intent, 6000 ]
    travel_to(at("07:45")) { Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: Time.current).call }
    report
    answer(agree)
    run_job(at("09:01"))
    intent
  end

  test "S$60 was taken before a S$50 class: the S$10 goes back by itself, staff give back the S$50, and each that fails is said and sent for itself" do
    with_payments do |airwallex|
      before = wallet_cents
      taken_early(airwallex)
      airwallex.refuse_refund = true
      travel_to(at("09:05")) { CardRefundsJob.perform_now }
      rest = CardRefund.sole
      assert_equal [ 1000, "failed", true ], [ rest.amount_cents, rest.status, rest.over_class_cost? ]
      assert_equal before + (3 * 4720), wallet_cents

      write("student")
      assert_equal "Give back 1 h (all of it): S$50 to Lisa's card", choices["refunded-60"]
      airwallex.refuse_refund = false
      decide("refunded-60")
      assert_equal before + (3 * 4720) - 5000, wallet_cents
      # Only the S$50 is the decision's: the S$10 that failed isn't said to be part of it, to Daniel or to Lisa.
      assert_equal [ 5000 ], place.disagreement.refunds.map(&:amount_cents)
      assert_equal "HiCoach looked into it. S$50 goes back to Lisa's card and comes off your wallet.", page("coach").line
      travel_to(at("15:06")) { CardRefundsJob.perform_now }
      assert_equal "HiCoach looked into it. S$50 goes back to your card. The bank can take some days to show it.", page("student").line
      assert_empty told("student_refund_failed")
      Payments::SendRefund.again!(rest.reload, by: staff)
      travel_to(at("15:10")) { CardRefundsJob.perform_now }
      assert_equal [ 1000, 5000 ], airwallex.refunds.values.map { _1[:amount_cents] }.sort
      assert_equal before + (3 * 4720) - 5000, wallet_cents
    end
  end

  # The three students' S$50 each, whatever has become of the S$10: students paid S$150, HiCoach's fee is S$8.40, Daniel received S$141.60.
  test "S$60 was taken before a S$50 class: the yearly statement has S$50, wherever the S$10 is, and less only what staff gave back" do
    year = ->(number) { Coach::IncomeStatement.new(CoachProfile.find(coach.id), year: number, now: t("2027-01-05 10:00")) }
    sums = ->(number = 2026) { year.(number).then { [ _1.paid, _1.fee, _1.received ] } }
    with_payments do |airwallex|
      before = sums.call
      more = -> { sums.call.zip(before).map { _1 - _2 } }
      right = [ 15_000, 840, 14_160 ]
      taken_early(airwallex)
      rest = CardRefund.sole
      assert_equal [ right, false ], [ more.call, rest.done? ], "on its way"
      airwallex.refuse_refund = true
      travel_to(at("09:05")) { CardRefundsJob.perform_now }
      assert_equal [ right, "failed" ], [ more.call, rest.reload.status ], "refused, and waiting for staff"

      # The spreadsheet and the PDF say the same.
      amounts = sums.call.map { format("%.2f", _1 / 100.0) }
      assert_equal "Total,#{amounts.join(',')}", year.(2026).to_csv.lines.last.strip
      pdf = Coach::IncomeStatementPdf.new(year.(2026)).render
      sums.call.each { assert_includes pdf, Copy.signed_money(_1).delete_prefix("S$") }

      travel_to(at("10:00")) { Payments::SendRefund.by_hand!(rest, note: "By PayNow", hicoach_paid_cents: 1000, by: staff, now: Time.current) }
      assert_equal [ right, true ], [ more.call, rest.reload.settled_by_hand? ], "settled by hand"
      rest.update_columns(created_at: t("2027-01-02 09:00"))
      assert_equal [ right, 0 ], [ more.call, year.(2027).paid ], "sent in the next year"
      rest.update_columns(created_at: at("09:01"))

      airwallex.refuse_refund = false
      write("student")
      decide("refunded-30")
      given = place.disagreement.refunds.sole.amount_cents
      assert_operator given, :<, 5000
      assert_equal [ 15_000 - given, 840, 14_160 - given ], more.call, "staff gave back a part of it"
    end
  end

  test "S$60 was taken before the class, the no-show was agreed to and it went back, then Daniel was right after all: Lisa pays S$50 once, and he is paid once" do
    with_payments do |airwallex|
      before = wallet_cents
      taken_early(airwallex, agree: true)
      2.times { run_job(at("09:05")) }
      travel_to(at("09:06")) { CardRefundsJob.perform_now }
      assert_equal [ [ 6000 ], before ], [ airwallex.refunds.values.map { _1[:amount_cents] }, wallet_cents ]
      write("coach")
      decide("charged")
      2.times { run_job(at("15:05")) }
      travel_to(at("15:06")) { CardRefundsJob.perform_now }
      assert_equal 5000, charged["Chloe"]
      assert_equal [ before + 4720, 6000 ], [ wallet_cents, airwallex.refunds.values.sum { _1[:amount_cents] } ]
      assert_equal 5000, airwallex.captured.sum(&:last) - 6000
    end
  end

  # The S$60 was on its way back when the bank turned that refund down. The S$50 the class costs comes out of it (M240).
  def turned_down(airwallex, time)
    airwallex.refund_becomes(CardRefund.sole.airwallex_id, "FAILED", failure_reason: "closed")
    travel_to(time) { CardRefundsJob.perform_now }
  end

  def assert_the_s60_paid(airwallex, before)
    2.times { |n| run_job(at("15:1#{n}")) }
    travel_to(at("15:12")) { CardRefundsJob.perform_now }
    assert_equal before + 4720, wallet_cents
    # Taken once, and the S$10 the class didn't cost is back.
    assert_equal 5000, airwallex.captured.sum(&:last) - airwallex.refunds.values.reject { _1[:state] == "FAILED" }.sum { _1[:amount_cents] }
    assert_equal [ 6000 ], airwallex.captured.map(&:last)
    assert_equal [ 0, 0 ], [ CardRefund.waiting_for_staff.count, UnpaidCharge.owing.where(group_class_place: place).count ]
  end

  test "the S$60 couldn't go back, then Daniel was right after all: S$50 of it pays for the class, S$10 goes back, and Lisa's card isn't asked" do
    with_payments do |airwallex|
      before = wallet_cents
      taken_early(airwallex, agree: true)
      run_job(at("09:05"))
      travel_to(at("09:06")) { CardRefundsJob.perform_now }
      turned_down(airwallex, at("09:20"))
      write("coach")
      assert_equal "Charge it after all: S$50, from the S$60 already taken from Lisa's card", choices["charged"]
      decide("charged")
      assert_the_s60_paid(airwallex, before)
    end
  end

  test "Daniel is right while the S$60 is on its way back, Lisa's card says no, and then the refund is turned down: S$50 of it pays what she owes" do
    with_payments do |airwallex|
      before = wallet_cents
      taken_early(airwallex, agree: true)
      run_job(at("09:05"))
      travel_to(at("09:06")) { CardRefundsJob.perform_now }
      write("coach")
      decide("charged")
      airwallex.decline_with = "insufficient_funds"
      run_job(at("15:05"))
      assert_equal 5000, UnpaidCharge.owing.find_by!(group_class_place: place).amount_cents
      turned_down(airwallex, at("15:06"))
      assert_the_s60_paid(airwallex, before)
    end
  end

  %w[WON LOST].each do |result|
    test "her bank decides about the S$60 taken before a S$50 class, then #{result}: staff wait for it, and nobody has the money twice" do
      with_payments do |airwallex|
        before = wallet_cents
        intent = taken_early(airwallex)
        bank = lambda do |status, clock|
          airwallex.dispute_becomes("dst_1", intent_id: intent, stage: "CHARGEBACK", status: status, amount_cents: 6000)
          travel_to(at(clock)) { Payments::Chargeback.new("dst_1", now: Time.current).call }
        end
        bank.("REQUIRES_RESPONSE", "09:03")
        travel_to(at("09:05")) { CardRefundsJob.perform_now }
        write("student")
        assert_equal [ "unchanged" ], choices.keys
        assert_equal before + (2 * 4720) - 5000, wallet_cents, "his pay for her place waits for the decision"

        bank.(result, "14:00")
        if result == "WON"
          decide("refunded-60")
          Payments::SendRefund.again!(CardRefund.find_by!(amount_cents: 1000), by: staff)
          travel_to(at("15:10")) { CardRefundsJob.perform_now }
          assert_equal [ 1000, 5000 ], airwallex.refunds.values.map { _1[:amount_cents] }.sort
        else
          assert_equal [ "unchanged" ], choices.keys
          assert_empty airwallex.refunds
          decide("unchanged")
        end
        assert_equal before + (2 * 4720) + 4720 - 5000, wallet_cents
      end
    end
  end

  # S$60 was taken before a S$50 class. Staff give back S$25 of the S$50, and neither that nor the S$10 the class didn't cost
  # reaches her card. The S$10 is what HiCoach still holds (M148), the S$25 came off Daniel already.
  def two_failed_refunds(airwallex)
    @before = wallet_cents + (3 * 4720)
    @intent = taken_early(airwallex)
    airwallex.refuse_refund = true
    travel_to(at("09:05")) { CardRefundsJob.perform_now }
    write("student")
    decide("refunded-30")
    travel_to(at("15:05")) { CardRefundsJob.perform_now }
    assert_equal [ [ 1000, "failed", true ], [ 2500, "failed", false ] ], CardRefund.order(:amount_cents).map { [ _1.amount_cents, _1.status, _1.over_class_cost? ] }
    assert_equal 2500, off_daniel
    airwallex.refuse_refund = false
  end

  def off_daniel = @before - wallet_cents
  def bank_answers(airwallex, status, cents, clock, stage: "CHARGEBACK", id: "dst_1")
    airwallex.dispute_becomes(id, intent_id: @intent, stage: stage, status: status, amount_cents: cents)
    travel_to(at(clock)) { Payments::Chargeback.new(id, now: Time.current).call }
  end

  # What the bank takes => what is off Daniel in all, and what is still to go to Lisa of the S$10 and the S$25.
  { 400 => [ 2500, 600, 2500 ], 1000 => [ 2500, 0, 2500 ], 2500 => [ 4000, 0, 2500 ], 3500 => [ 5000, 0, 2500 ], 5000 => [ 5000, 0, 1000 ], 6000 => [ 5000, 0, 0 ] }.each do |takes, (off, rest, given)|
    test "neither the S$10 nor staff's S$25 went back, and the bank takes #{takes} cents: #{off} is off Daniel in all, and Lisa never gets more than S$60" do
      with_payments do |airwallex|
        two_failed_refunds(airwallex)
        bank_answers(airwallex, "REQUIRES_RESPONSE", takes, "16:00")
        bank_answers(airwallex, "LOST", takes, "17:00")
        assert_equal off, off_daniel
        refunds = CardRefund.order(:amount_cents).to_a
        still = ->(refund) do
          why = Payments::Chargeback.why_no_refund(refund)
          next refund.amount_cents if why.nil?

          why.end_with?("isn't sent any more.") ? 0 : why[/S\$(\d+) of the/, 1].to_i * 100
        end
        assert_equal [ rest, given ], refunds.map(&still)
        note = Payments::Chargeback.note(CardDispute.sole)
        assert_includes note, "#{Copy.money([ takes, 1000 ].min)} comes from what HiCoach still held of this payment, so don't give that back again"
        assert_no_match(/HiCoach bears|S\$35|class didn't cost/, note)
        assert_equal takes > 3500, note.include?("the coach had given back S$25 for a refund that didn't go through: don't send it again")

        # Staff do what they read. HiCoach wins after all: what the bank had is Lisa's, once, and Daniel is only out what staff gave.
        travel_to(at("18:00")) { refunds.zip([ rest, given ]).each { |refund, paid| Payments::SendRefund.by_hand!(refund, note: "By PayNow", hicoach_paid_cents: paid, by: staff, now: Time.current) } }
        capture_error_reports(Payments::Chargeback::CameBack) { bank_answers(airwallex, "WON", takes, "19:00") }
        assert_equal 2500, off_daniel
        assert_equal 3500 - rest - given, CardRefund.waiting_for_staff.sum(:amount_cents)
        assert_equal [ 1000, 2500 ], CardRefund.all.group_by(&:over_class_cost?).values_at(true, false).map { |all| all.sum(&:amount_cents) }
      end
    end
  end

  # What HiCoach refunds at Airwallex for the bank's enquiry => what is off Daniel in all.
  { 1000 => 2500, 2500 => 2500, 3500 => 2500, 5000 => 4000, 6000 => 5000 }.each do |refunded, off|
    test "neither went back, and #{refunded} cents are refunded for the bank's enquiry: #{off} is off Daniel in all" do
      with_payments do |airwallex|
        two_failed_refunds(airwallex)
        bank_answers(airwallex, "ACCEPTED", 6000, "16:00", stage: "RFI")
        made = travel_to(at("16:30")) { airwallex.refund_in_web_app(@intent, refunded) }
        travel_to(at("17:00")) { Payments::Chargeback.new("dst_1", now: Time.current).record_refund([ made ], by: staff) }
        assert_equal off, off_daniel
      end
    end
  end

  test "neither went back, the bank has S$10 and then S$25 is refunded for another enquiry: only staff's S$25 is off Daniel" do
    with_payments do |airwallex|
      two_failed_refunds(airwallex)
      bank_answers(airwallex, "LOST", 1000, "16:00", id: "dst_0")
      bank_answers(airwallex, "ACCEPTED", 2500, "16:10", stage: "RFI")
      made = travel_to(at("16:30")) { airwallex.refund_in_web_app(@intent, 2500) }
      travel_to(at("17:00")) { Payments::Chargeback.new("dst_1", now: Time.current).record_refund([ made ], by: staff) }
      assert_equal 2500, off_daniel
    end
  end

  # M157 and M148 together: staff decide while the bank only asks, so the S$25 is off Daniel and waits, and so does the S$10.
  { 1000 => 2500, 3500 => 5000 }.each do |takes, off|
    test "staff give back S$25 while her bank only asks, and then it takes #{takes} cents: #{off} is off Daniel, and S$25 again when it is won" do
      with_payments do |airwallex|
        @before = wallet_cents + (3 * 4720)
        @intent = taken_early(airwallex)
        bank_answers(airwallex, "REQUIRES_RESPONSE", 6000, "09:03", stage: "RFI")
        travel_to(at("09:05")) { CardRefundsJob.perform_now }
        write("student")
        decide("refunded-30")
        travel_to(at("15:05")) { CardRefundsJob.perform_now }
        assert_equal [ [ 1000, "failed" ], [ 2500, "failed" ], 2500 ], [ *CardRefund.order(:amount_cents).pluck(:amount_cents, :status), off_daniel ]

        bank_answers(airwallex, "REQUIRES_RESPONSE", takes, "16:00")
        assert_equal off, off_daniel
        bank_answers(airwallex, "WON", takes, "17:00")
        assert_equal [ 2500, 3500 ], [ off_daniel, CardRefund.waiting_for_staff.sum(:amount_cents) ]
      end
    end
  end

  # The S$10 is on its way to the card when the bank takes nearly all of the S$60, so staff settle their S$25 with S$0, as they
  # read. Then the S$10 fails, and HiCoach has S$10 that the bank's money doesn't cover.
  def ten_sent_when_bank_takes(airwallex, cents, *more)
    two_failed_refunds(airwallex)
    travel_to(at("15:30"))
    Payments::SendRefund.again!(CardRefund.find_by!(amount_cents: 1000), by: staff)
    CardRefundsJob.perform_now
    assert_equal "sent", CardRefund.find_by!(amount_cents: 1000).status
    [ [ "CHARGEBACK", "LOST", cents, "dst_1" ], *more ].each_with_index do |(stage, status, takes, id), i|
      bank_answers(airwallex, status, takes, "16:0#{i}", stage: stage, id: id)
    end
  end

  def ten_fails(airwallex, clock)
    travel_to(at(clock))
    airwallex.refund_becomes(CardRefund.where(status: "sent").sole.airwallex_id, "FAILED", failure_reason: "The card is closed")
    2.times { CardRefundsJob.perform_now }
  end

  # Each refund that waits for staff and what of it they read is Lisa's: they settle it with that. While an enquiry is still
  # open the page names no sum, and here they give nothing then.
  def staff_settle_what_they_read(clock)
    travel_to(at(clock))
    CardRefund.waiting_for_staff.order(:amount_cents).to_a.select { Payments::Chargeback.can_settle?(_1) }.map do |refund|
      why = Payments::Chargeback.why_no_refund(CardRefund.find(refund.id))
      cents = if why.nil? then refund.amount_cents
      else why.end_with?("isn't sent any more.") || why.include?("another enquiry") ? 0 : why[/S\$(\d+) of the/, 1].to_i * 100
      end
      Payments::SendRefund.by_hand!(CardRefund.find(refund.id), note: "Sorted", hicoach_paid_cents: cents, by: staff, now: Time.current)
      [ refund.amount_cents, cents ]
    end
  end

  # The four orders that random runs of the bank's and staff's steps found (24 Dec 2026), and what of the S$60 is then Lisa's.
  { "the bank has S$50" => [ 5000, [], 1000 ], "the bank took it twice over" => [ 5000, [ [ "PRE_ARBITRATION", "LOST", 5000, "dst_1" ] ], 1000 ],
    "the bank has S$59" => [ 5900, [], 100 ], "the bank has S$59 and asks about S$1" => [ 5900, [ [ "RFI", "CHALLENGED", 100, "dst_2" ] ], 100 ] }.each do |name, (takes, more, hers)|
    test "#{name}, staff settle their S$25 with S$0, and then the S$10 fails: S$#{hers / 100} is on their list again, once" do
      with_payments do |airwallex|
        ten_sent_when_bank_takes(airwallex, takes, *more)
        assert_equal [ [ 2500, 0 ] ], staff_settle_what_they_read("17:00")
        ten_fails(airwallex, "18:00")
        assert_equal 5000, off_daniel
        assert_equal [ 1000, 2500 ], CardRefund.waiting_for_staff.pluck(:amount_cents).sort
        given = CardRefund.find_by!(amount_cents: 2500)
        assert_equal "Another refund of this payment failed after staff had marked S$25 as settled (\"Sorted\"). The bank's money covers less of it now. " \
                     "The rest is the student's, unless they got it already", given.failure_reason
        bank_answers(airwallex, "WON", 100, "18:30", stage: "RFI", id: "dst_2") if CardDispute.exists?(airwallex_id: "dst_2")
        assert_equal [ [ 1000, 0 ], [ 2500, hers ] ], staff_settle_what_they_read("19:00")
        assert_empty CardRefund.waiting_for_staff
        CardRefundsJob.perform_now
        assert_empty CardRefund.waiting_for_staff
        assert_equal 5000, off_daniel
      end
    end
  end

  test "the bank has S$59 and later S$1 more, staff settle the S$25 with S$0, the S$10 fails, and both are won: Lisa has S$35 in all, once" do
    with_payments do |airwallex|
      ten_sent_when_bank_takes(airwallex, 5900, [ "RFI", "CHALLENGED", 100, "dst_2" ])
      staff_settle_what_they_read("17:00")
      bank_answers(airwallex, "LOST", 100, "17:30", id: "dst_2")
      ten_fails(airwallex, "18:00")
      paid = staff_settle_what_they_read("19:00").sum(&:last)
      assert_equal 0, paid, "the bank gave her all S$60"
      capture_error_reports(Payments::Chargeback::CameBack) do
        bank_answers(airwallex, "WON", 100, "20:00", stage: "PRE_ARBITRATION", id: "dst_2")
        bank_answers(airwallex, "WON", 5900, "20:10", stage: "PRE_ARBITRATION")
      end
      assert_equal 3500, paid + staff_settle_what_they_read("21:00").sum(&:last)
      assert_equal [ 2500, 3500 ], [ off_daniel, CardRefund.sum(:amount_cents) ]
    end
  end

  test "the bank has S$20, staff settle their S$25 with S$25, and then the S$10 fails: nothing is listed twice" do
    with_payments do |airwallex|
      ten_sent_when_bank_takes(airwallex, 2000)
      assert_equal [ [ 2500, 2500 ] ], staff_settle_what_they_read("17:00")
      ten_fails(airwallex, "18:00")
      assert_equal [ 1000 ], CardRefund.waiting_for_staff.pluck(:amount_cents)
    end
  end

  test "the server stops between the S$10 that failed and the bank's disputes: the next run does both" do
    with_payments do |airwallex|
      ten_sent_when_bank_takes(airwallex, 5000)
      staff_settle_what_they_read("17:00")
      travel_to(at("18:00"))
      airwallex.refund_becomes(CardRefund.where(status: "sent").sole.airwallex_id, "FAILED", failure_reason: "The card is closed")
      stops = ->(*, **) { raise "the server stopped" }
      Payments::Chargeback.stub(:follow, stops) { capture_error_reports(RuntimeError) { CardRefundsJob.perform_now } }
      assert_empty Notification.where(kind: "refund_failed").where("created_at >= ?", at("18:00"))
      2.times { CardRefundsJob.perform_now }
      assert_equal [ 1000, 2500 ], CardRefund.waiting_for_staff.pluck(:amount_cents).sort
      assert_equal 5000, off_daniel
    end
  end

  test "the bank gives its S$30 back while HiCoach asks Airwallex about the S$10: what is Lisa's of the S$25 is listed once" do
    with_payments do |airwallex|
      ten_sent_when_bank_takes(airwallex, 3000)
      assert_equal [ [ 2500, 2000 ] ], staff_settle_what_they_read("17:00")
      travel_to(at("18:00"))
      ask = airwallex.method(:refund)
      meanwhile = lambda do |id|
        capture_error_reports(Payments::Chargeback::CameBack) { bank_answers(airwallex, "WON", 3000, "18:00", stage: "PRE_ARBITRATION") }
        ask.call(id)
      end
      airwallex.stub(:refund, meanwhile) { CardRefundsJob.perform_now }
      assert_equal [ 500 ], CardRefund.waiting_for_staff.pluck(:amount_cents)
      assert_equal 3500, CardRefund.sum(:amount_cents)
    end
  end

  # Daniel gives back S$25 with staff's decision and S$25 for the first dispute, so there is nothing left for the second one's S$1.
  # When the S$10 fails, S$10 of the first comes from that, and there is room for the S$1, whichever dispute is worked out first.
  test "two disputes have S$25 and S$1 when the S$10 fails: S$41 is off Daniel in all, and he is told what is back, once" do
    with_payments do |airwallex|
      ten_sent_when_bank_takes(airwallex, 2500, [ "CHARGEBACK", "LOST", 100, "dst_2" ], [ "PRE_ARBITRATION", "LOST", 2500, "dst_1" ])
      assert_equal 5000, off_daniel
      ten_fails(airwallex, "18:00")
      assert_equal 4100, off_daniel
      assert_equal 2600, CardDispute.all.sum { Payments::Chargeback.from_held_cents(_1) + _1.taken_cents }
    end
  end

  test "Lisa's card said no and HiCoach paid Daniel, then staff give it all back: she owes nothing, and what he was paid comes off his wallet" do
    with_payments do |airwallex|
      before = wallet_cents
      everyone_joins
      CardPayment.where(group_class_place: place).update_all(status: "released", settled_at: at("07:30"))
      lisa.payment_cards.update_all(status: "replaced")
      report
      answer(false)
      run_job(at("09:01"))
      travel_to(at("09:30")) { Payments::Unpaid.cover(place.unpaid_charge, by: staff, now: Time.current) }
      write("student")
      decide("refunded-60")
      assert_equal "HiCoach's decision on a class", Coach::Wallet.taken_for(coach.coach_earnings)
      assert_equal [ before + (2 * 4720), UnpaidCharge::NOBODY ], [ wallet_cents, place.unpaid_charge.paid_to ]
      assert_empty airwallex.refunds
    end
  end

  test "Lisa's bank has her S$50: nothing goes back from here, and it can be left as it is" do
    with_payments do
      held(agree: false)
      dispute(place.card_payments.find_by!(status: "charged"), 5000).update!(stage: "CHARGEBACK")
      write("student", time: at("12:30"))
      assert_equal [ "unchanged" ], choices.keys
      assert_equal "Lisa disputed this payment with the bank, so it can't go back to the card from here. See Disputes.",
                   Disagreements::GiveBack.for(place, now: at("15:00")).problem
      assert_match(/disputed/, refused { decide("refunded-60") })
      assert_not place.disagreement.decided?
      assert_empty CardRefund.all
      decide("unchanged")
      assert place.disagreement.decided?
    end
  end

  # While the bank only asks, staff decide as for a lesson (Joshua, M157). { how it ends => [ what the bank says next, how much it
  # takes, what HiCoach sends to the card, what staff settle by hand ] }, for Chloe's S$50 and for S$36 of Marcus's month.
  {
    "the bank drops it" => [ [ %w[RFI REVERSED] ], 0, 5000, 0 ],
    "the bank takes S$50" => [ [ %w[CHARGEBACK REQUIRES_RESPONSE], %w[CHARGEBACK LOST] ], 5000, 0, 0 ],
    "the bank takes S$30" => [ [ %w[CHARGEBACK REQUIRES_RESPONSE], %w[CHARGEBACK LOST] ], 3000, 0, 2000 ],
    "it runs out unanswered and staff end it" => [ [ %w[RFI EXPIRED], :end_enquiry ], 0, 5000, 0 ],
    "it runs out unanswered and the bank takes S$50 after all" => [ [ %w[RFI EXPIRED], %w[CHARGEBACK LOST] ], 5000, 0, 0 ]
  }.each do |how, (steps, bank_cents, sent, settled)|
    [ %i[ask decide], %i[decide ask] ].each do |order|
      test "a class's S$50 decided, #{order.first} first, then #{how}: Daniel pays S$50 once and Lisa has it once" do
        with_payments do |airwallex|
          held(agree: false)
          before = wallet_cents
          write("student")
          payment = place.card_payments.find_by!(status: "charged")
          order.each { _1 == :decide ? decide("refunded-60") : bank_says(airwallex, payment, %w[RFI REQUIRES_RESPONSE], 5000, at("14:00")) }
          travel_to(at("16:00")) { 2.times { CardRefundsJob.perform_now } }
          assert_empty airwallex.refunds
          assert_equal before - 5000, wallet_cents
          reads = GroupClasses::Details.call(GroupClass.find(@class.id), now: at("16:01"))[:students].find { _1[:dispute_line] }[:dispute_line]
          assert_equal "Lisa's bank is asking about this payment. S$50 goes back to Lisa's card once the bank has finished. It is off your wallet already, for Lisa.", reads
          steps.each do |step|
            if step == :end_enquiry then travel_to(at("17:00")) { Payments::Chargeback.end_enquiry!(CardDispute.sole, note: "Closed", by: staff, now: Time.current) }
            else bank_says(airwallex, payment, step, bank_cents.zero? ? 5000 : bank_cents, at("17:00"))
            end
            assert_equal before - 5000, wallet_cents, step
          end
          refund = CardRefund.sole
          travel_to(at("18:00")) do
            if sent.positive? then Payments::SendRefund.again!(refund, by: staff)
            else assert_raises(Admin::Refused) { Payments::SendRefund.again!(refund, by: staff) }
            end
            2.times { CardRefundsJob.perform_now }
            Payments::SendRefund.by_hand!(refund, note: "Paid by PayNow", hicoach_paid_cents: settled, by: staff, now: Time.current) if settled.positive?
          end
          assert_equal sent, airwallex.refunds.values.sum { _1[:amount_cents] }
          assert_equal [ 5000, before - 5000 ], [ bank_cents + sent + settled, wallet_cents ]
        end
      end
    end
  end

  # The month's S$180 pays for more classes than this one.
  { "drops it" => [ %w[RFI REVERSED], 3600 ], "takes the month's payment" => [ %w[CHARGEBACK LOST], 0 ] }.each do |how, (ends, sent)|
    test "S$36 of Marcus's month decided while his bank asks about it, then the bank #{how}: it goes back once" do
      with_payments do |airwallex|
        marcuss = month_reported(agree: false)
        run_job(t("2026-12-17 09:01"))
        before = wallet_cents
        write("student", on: marcuss, by: users(:marcus), time: t("2026-12-17 10:00"))
        month = marcuss.paid_month_share.class_month
        bank_says(airwallex, month, %w[RFI REQUIRES_RESPONSE], month.amount_cents, t("2026-12-17 11:00"))
        decide("refunded-60", on: marcuss, time: t("2026-12-17 12:00"))
        assert_equal before - 3600, wallet_cents
        travel_to(t("2026-12-17 12:10")) { CardRefundsJob.perform_now }
        waits = "S$36 goes back to your card once the bank has finished looking into this payment."
        assert_equal "HiCoach looked into it. #{waits}", page("student", viewer: users(:marcus), on: marcuss, time: t("2026-12-17 12:15")).line
        assert_equal "Paid monthly, S$36 goes back once the bank has finished looking into this payment", Student::PaymentLine.new(marcuss.reload, users(:marcus)).call
        # Another parent reads nothing about Marcus's bank (P57).
        assert_equal "Paid monthly, S$36 isn't sent back yet", Student::PaymentLine.new(marcuss, users(:priya)).call
        # A month's refund isn't tied to its class, so its own notice comes too.
        assert_equal 1, told("refund_failed").size
        bank_says(airwallex, month, ends, month.amount_cents, t("2026-12-17 13:00"))
        travel_to(t("2026-12-17 14:00")) do
          again = -> { Payments::SendRefund.again!(CardRefund.sole, by: staff) }
          sent.positive? ? again.call : assert_raises(Admin::Refused, &again)
          2.times { CardRefundsJob.perform_now }
        end
        assert_equal sent, airwallex.refunds.values.sum { _1[:amount_cents] }
        assert_equal before - 3600, wallet_cents if sent.positive?
      end
    end
  end

  test "the bank holds the month's payment before the S$36 is sent: nobody reads that it went back, until staff settle it" do
    with_payments do |airwallex|
      place = month_reported(agree: false)
      run_job(t("2026-12-17 09:05"))
      write("student", on: place, by: users(:marcus), time: t("2026-12-17 10:00"))
      time = t("2026-12-17 11:00")
      decide("refunded-60", on: place, time: time)
      line = -> { Student::PaymentLine.new(place.reload, users(:marcus)).call }
      said = ->(side) { page(side, viewer: side == "coach" ? daniel : users(:marcus), on: place, time: time).line }
      staff_read = -> { Admin::ClassPlaceMoney.new(place.reload).lines.first.to_h.values.join(": ") }
      assert_match(/S\$36 went back to your card/, line.call)
      assert_match(/S\$36 goes back to your card/, said.("student"))
      sent = place.paid_month_share.class_month.card_refunds.sole
      sent.update!(status: "done")
      assert_match(/S\$36 went back to your card/, said.("student"))
      sent.update!(status: "starting")
      assert_match(/S\$36 given back to the card/, staff_read.call)

      month = place.paid_month_share.class_month
      dispute(month, month.amount_cents)
      travel_to(t("2026-12-17 13:00")) { CardRefundsJob.perform_now }
      assert_empty airwallex.refunds
      waits = "once the bank has finished looking into this payment"
      assert_equal "Paid monthly, S$36 goes back #{waits}", line.call
      assert_equal "HiCoach looked into it. S$36 goes back to your card #{waits}.", said.("student")
      assert_equal "HiCoach looked into it. S$36 goes back to Marcus's card #{waits}. It is off your wallet already.", said.("coach")
      assert_match(/S\$36 didn't go back to the card \(see Disagreements\)/, staff_read.call)
      told_once = [ [ users(:marcus), "S$36 of what you paid for your place in Tennis group class in December can't go back to your card while your bank looks at your dispute." ] ]
      assert_equal told_once, told("refund_failed")
      assert_equal "/my/classes/#{place.group_class_id}", Push::Words.for(Notification.find_by!(kind: "refund_failed")).address
      month.card_disputes.sole.destroy!
      month.card_refunds.sole.update!(status: "starting")
      airwallex.refuse_refund = true
      travel_to(t("2026-12-17 14:00")) { CardRefundsJob.perform_now }
      assert_equal [ "failed", told_once ], [ month.card_refunds.sole.status, told("refund_failed") ], "not told again when it fails again"

      month.card_refunds.sole.update!(settled_by: staff, settled_at: t("2026-12-18 10:00"), settled_note: "Refunded in Airwallex.")
      assert_equal "Paid monthly, S$36 was settled another way", line.call
      assert_equal "HiCoach looked into it. S$36 was settled another way.", said.("student")
    end
  end

  test "the bank holds the payment of one class before its S$50 is sent: nobody reads that it went back" do
    with_payments do |airwallex|
      held(agree: false)
      write("student")
      decide("refunded-60")
      dispute(place.card_payments.find_by!(status: "charged"), 5000)
      travel_to(at("16:00")) { CardRefundsJob.perform_now }
      assert_empty airwallex.refunds
      waits = "once the bank has finished looking into this payment"
      assert_equal "HiCoach looked into it. S$50 goes back to your card #{waits}.", page("student").line
      assert_equal "S$50 charged to your card, S$50 goes back #{waits}", Student::PaymentLine.new(place.reload, lisa).call
      assert_equal [ [ lisa, "Chloe's place in Beginners' clinic on Wed 16 Dec, 8:00 am: S$50 goes back to your card #{waits}." ] ], told("refund_failed")
    end
  end

  test "her S$50 can't be sent, then goes after all: Daniel and Lisa each hear it once, about Chloe's place" do
    with_payments do |fake|
      held(agree: false)
      write("student")
      decide("refunded-60")
      fake.refuse_refund = true
      travel_to(at("15:05")) { CardRefundsJob.perform_now }
      place = "Chloe's place in Beginners' clinic on Wed 16 Dec, 8:00 am"
      assert_equal [ [ daniel, "#{place}: S$50 couldn't be sent back to Lisa's card yet. HiCoach sorts that out. Nothing more comes off your wallet for it." ] ],
                   told("student_refund_failed")
      assert_equal "/classes/#{@class.id}", Push::Words.for(Notification.find_by!(kind: "student_refund_failed")).address

      fake.refuse_refund = false
      travel_to(at("15:10")) do
        Payments::SendRefund.again!(CardRefund.sole, by: staff)
        CardRefundsJob.perform_now
        assert_empty told("refund_sent"), "it can still fail"
        fake.refund_becomes(CardRefund.sole.airwallex_id, "SETTLED")
        2.times { CardRefundsJob.perform_now }
      end
      assert_equal [ [ lisa, "#{place}: S$50 was sent back to your card after all. It can take a few days to show." ] ], told("refund_sent")
      assert_equal 1, told("refund_failed").size
    end
  end

  test "a month's refund that no decision sent tells whoever paid the month, by the month" do
    with_payments do |airwallex|
      place = month_reported(agree: false)
      place.paid_month_share.class_month.card_refunds.create!(amount_cents: 3600)
      airwallex.refuse_refund = true
      travel_to(t("2026-12-17 14:00")) { CardRefundsJob.perform_now }
      assert_equal [ [ "failed" ], [ [ users(:marcus), "S$36 of what you paid for your place in Tennis group class in December couldn't be sent back to your card. HiCoach sorts that out." ] ] ],
                   [ CardRefund.pluck(:status), told("refund_failed") ]
    end
  end

  test "a month some of which was given back in Airwallex's web app: the S$36 isn't sent on top of it, and waits for staff" do
    with_payments do |airwallex|
      place = month_reported(agree: false)
      run_job(t("2026-12-17 09:05"))
      write("student", on: place, by: users(:marcus), time: t("2026-12-17 10:00"))
      airwallex.refund_in_web_app(ClassMonth.paid.sole.intent_id, 3600)
      decide("refunded-60", on: place, time: t("2026-12-17 11:00"))
      2.times { travel_to(t("2026-12-17 11:05")) { CardRefundsJob.perform_now } }
      assert_equal [ [ 3600, "failed" ] ], CardRefund.waiting_for_staff.pluck(:amount_cents, :status)
      assert_equal 3600, airwallex.refunds.values.sum { _1[:amount_cents] }
      assert_match(/given back at Airwallex by hand/, CardRefund.sole.failure_reason)
      assert_empty told("refund_failed"), "the payer has money on the card already"
    end
  end

  test "a month disputed with the bank can't be given back or charged again" do
    with_payments do
      place = month_reported(agree: true)
      run_job(t("2026-12-17 09:05"))
      month = place.paid_month_share.class_month
      dispute(month, month.amount_cents)
      write("coach", on: place, time: t("2026-12-17 10:00"))
      assert_match(/disputed with the bank/, refused { decide("charged", on: place, time: t("2026-12-17 11:00")) })
      assert_not place.reload.disagreement.decided?
      assert place.no_show_report.accepted?
    end
  end

  # --- Accounts and siblings ---------------------------------------------------------------------------

  test "neither account can close while HiCoach decides" do
    with_payments do
      held(agree: false)
      write("student")
      waits = lambda do |time|
        travel_to(time) do
          [ Student::CloseAccount.new(lisa, now: time).outstanding.find { _1.code == "my_deciding" },
            Coach::CloseAccount.new(coach, now: time).outstanding.find { _1.code == "deciding" } ].map { _1&.line }
        end
      end
      assert_equal [ "HiCoach is still deciding about 1 class place you booked.", "HiCoach is still deciding about 1 class place." ], waits.(at("10:05"))
      decide("unchanged")
      assert_equal [ nil, nil ], waits.(at("15:05"))
    end
  end

  test "Lisa's account is switched off when Daniel is found right: nothing is charged until it is on again" do
    # The sample lessons are charged by a job of their own.
    Lesson.where(status: "confirmed").update_all(status: "declined")
    with_payments do
      held(agree: true)
      write("coach")
      assert_nil after_all.note
      lisa.update!(switched_off_at: at("12:00"))
      assert_equal "Charge it after all: S$50 to Lisa's card once the account is on again", choices["charged"]
      assert_equal "Lisa's account is switched off, so S$50 can't be charged now. If you charge it after all, the card is charged once the account is on " \
                   "again, and Daniel is paid then. HiCoach can pay Daniel before that: open Lisa's page, under Account.", after_all.note
      decide("charged")
      run_job(at("15:05"))
      assert_nil charged["Chloe"]
      assert_equal "S$50 isn't charged, because Lisa's account is switched off. HiCoach can pay Daniel: open Lisa's page, under Account.", after_all.not_charged_line
      said = "HiCoach looked into it and decided the class went ahead. S$50 for it can't be charged right now"
      assert_equal [ "#{said}.", "#{said}, so you aren't paid for it yet." ], %w[student coach].map { page(_1).line }
      travel_to(at("15:06")) do
        assert_equal [ [ "Group class", 5000, place ] ], SwitchedOff.not_charged(lisa, now: Time.current).map { _1.values_at(:what, :cents, :subject) }
        assert_includes SwitchedOff.not_charged_payers(User.all, now: Time.current), lisa
        assert_empty SwitchedOff.not_charged(users(:priya), now: Time.current)
        assert_includes Coach::CloseAccount.new(coach, now: Time.current).outstanding.map(&:code), "settling"
        assert_includes Student::CloseAccount.new(lisa, now: Time.current).outstanding.map(&:code), "my_settling"
        assert_not_includes Student::CloseAccount.new(users(:priya), now: Time.current).outstanding.map(&:code), "my_settling"
      end
      lisa.update!(switched_off_at: nil)
      run_job(at("15:10"))
      assert_equal 5000, charged["Chloe"]
      assert_equal "HiCoach looked into it and decided the class went ahead, so Chloe's place is charged in full.", page("student").line
      assert_not_includes travel_to(at("15:11")) { Student::CloseAccount.new(lisa, now: Time.current).outstanding.map(&:code) }, "my_settling"
    end
  end

  test "Lisa closed the account before Daniel is found right: nobody waits for it, and staff can have HiCoach pay Daniel" do
    Lesson.where(status: "confirmed").update_all(status: "declined")
    with_payments do
      held(agree: true)
      write("coach")
      lisa.update!(closed_at: at("12:00"))
      assert_equal "Charge it after all: S$50 to Lisa's card, but the card of a closed account can't be charged", choices["charged"]
      assert_equal "Lisa's account is closed, so S$50 can't be charged, now or later. If you charge it after all, Daniel is only paid if HiCoach pays: " \
                   "open Lisa's page, under Account.", after_all.note
      decide("charged")
      2.times { |n| run_job(at("15:05") + n * 5.minutes) }
      assert_empty charged
      assert @class.reload.settled_at
      travel_to(at("15:15")) do
        assert_not_includes Coach::CloseAccount.new(coach, now: Time.current).outstanding.map(&:code), "settling"
        %i[marcus priya].each { assert_not_includes Student::CloseAccount.new(users(_1), now: Time.current).outstanding.map(&:code), "my_settling" }
        assert_equal [ [ place, 5000 ] ], SwitchedOff.not_charged(lisa, now: Time.current).map { _1.values_at(:subject, :cents) }
        before = wallet_cents
        SwitchedOff.cover(place, by: staff, now: Time.current)
        assert_equal before + 4720, wallet_cents
        assert_empty SwitchedOff.not_charged(lisa, now: Time.current)
        assert_match(/\ALisa hasn't paid for Chloe's place in .+ yet\. HiCoach has paid you for it\.\z/,
                     Notification.where(user: coach.user, kind: "lesson_paid_later").sole.body)
        assert_equal "HiCoach looked into it and decided the class went ahead. HiCoach has paid you for it.", page("coach").line
      end
    end
  end

  test "a month paid ahead, Marcus's account is off: its money stays with Daniel as usual, and the S$36 that had gone back waits" do
    with_payments do
      place = month_reported(agree: true)
      users(:marcus).update!(switched_off_at: t("2026-12-17 08:40"))
      write("coach", on: place, time: t("2026-12-17 08:45"))
      assert_nil after_all(place).note, "nothing is asked of the card"
      assert_equal "Charge it after all: Marcus doesn't get S$36 of the month back", choices(place, time: t("2026-12-17 08:50"))["charged"]
      run_job(t("2026-12-17 09:05"))
      time = t("2026-12-17 11:00")
      assert_equal "Charge it after all: S$36 to Marcus's card once the account is on again", choices(place, time: time)["charged"]
      decide("charged", on: place, time: time)
      run_job(time + 5.minutes)
      assert_empty CardPayment.where(group_class_place: place, status: "charged")
      assert_match(/\AS\$36 isn't charged, because Marcus's account is switched off\./, after_all(place).not_charged_line)
    end
  end

  test "two siblings: each child's place is decided on its own" do
    with_payments do
      everyone_joins
      travel_to(now) { GroupClasses::Join.new(@class, lisa, now: now, child_names: [ "Ethan" ], child_birth_years: [ "2016" ]).call }
      ethan = @class.places.joins(:learner).find_by!(learners: { name: "Ethan" })
      [ place, ethan ].each { report(_1) }
      [ place, ethan ].each { answer(false, _1) }
      run_job(at("09:01"))
      assert_equal [ 5500, 5500 ], charged.values_at("Chloe", "Ethan")

      screen = ->(time) { GroupClasses::Page.new(GroupClass.find(@class.id), lisa, now: time) }
      assert_equal [ [ "Report for Chloe", "/home/classes/#{place.id}/disagree" ], [ "Report for Ethan", "/home/classes/#{ethan.id}/disagree" ] ],
                   screen.(at("10:00")).disagree_buttons.map { [ _1.label, _1.path ] }.sort
      write("student", "Nobody was with Chloe.")
      write("student", "Nobody was with Ethan.", on: ethan)
      decide("refunded-60")
      assert_nil ethan.reload.disagreement.decided_at
      decide("unchanged", on: ethan)
      assert_equal [ place.id ], CardRefund.all.map { _1.card_payment.group_class_place_id }
      assert_equal [ "Disagreement about Chloe's place", "Disagreement about Ethan's place" ], screen.(at("15:05")).disagreements.map { _1.page.title }.sort
      assert_empty screen.(at("15:05")).disagree_buttons
    end
  end

  # --- Nobody reported it during the class -----------------------------------------------------------
  #
  # Daniel doesn't come at 8:00, Lisa goes home without pressing "My coach didn't show up", and at 9:00 her S$50 is
  # charged. She can report it until Fri 18 Dec, 9:00 am, for her own place, and nothing moves before staff decide.
  # What moves when they give all of it back (Daniel had S$47.20 for the place):
  #
  #   Lisa's payment                             to Lisa                    off Daniel's wallet
  #   the card was charged S$50                  S$50 to the card           S$50
  #   the bank took S$60 for a S$50 place,       S$50 to the card           S$50 (the other S$10 stays with staff)
  #     before the class began or after it
  #   not paid, HiCoach paid Daniel meanwhile    S$50 not owed any more     S$47.20
  #   not paid, nobody paid Daniel               S$50 not owed any more     nothing
  #   charged, and Daniel was paid out already   S$50 to the card           S$50, from what he earns next
  #   disputed with the bank                     nothing from here          nothing from here

  # The class with no report of anybody's, and what is due charged at its end.
  def unreported
    everyone_joins
    run_job(at("09:01"))
  end

  test "nobody pressed the button during the class: Lisa alone can report it, from its end until 48 hours after it" do
    with_payments do
      unreported
      assert_equal [ false, true, true, false ], [ at("08:59"), at("09:00"), t("2026-12-18 08:59"), t("2026-12-18 09:00") ].map { open?("student", _1) }
      assert_equal([ false ], [ at("08:59"), at("09:00"), t("2026-12-18 08:59") ].map { open?("coach", _1) }.uniq)
      error = refusal { write("student", time: t("2026-12-18 09:01")) }
      assert_equal [ "cant_disagree", Copy.refusal("class_cant_disagree"), 0 ], [ error.code, error.message, Disagreement.count ]
      write("student", time: t("2026-12-18 08:59"))
      assert_equal [ place.id ], Disagreement.pluck(:group_class_place_id)
      assert_equal [ daniel ], told("lesson_disagreed").map(&:first)
      write("coach", "I was on court 3.", time: t("2026-12-18 12:00"))
      assert_equal "HiCoach has both sides and decides next.", page("student").line
    end
  end

  test "Lisa's report was for Chloe, and Daniel said after the class that he was there: she can report Ethan's place too" do
    with_payments do
      everyone_joins
      travel_to(now) { GroupClasses::Join.new(@class, lisa, now: now, child_names: [ "Ethan" ], child_birth_years: [ "2016" ]).call }
      ethan = @class.places.joins(:learner).find_by!(learners: { name: "Ethan" })
      report
      # Until he answers nobody is charged, and nobody pays if he agrees: there is nothing to report yet.
      assert_equal [ false, false ], [ place, ethan ].map { open?("student", at("09:20"), on: _1) }
      answer(false, time: at("09:30"))
      run_job(at("09:35"))
      buttons = GroupClasses::Page.new(@class.reload, lisa, now: at("09:40")).disagree_buttons.map(&:label)
      assert_equal [ "Report for Chloe", "Report for Ethan" ], buttons.sort
      write("student", on: ethan)
      decide("refunded-60", on: ethan)
      assert_equal [ [ ethan.id, 5500 ] ], CardRefund.all.map { [ _1.card_payment.group_class_place_id, _1.amount_cents ] }
      assert_nil place.disagreement
    end
  end

  test "while Marcus's report waits nobody else can report their place; once Daniel agrees there is nothing to pay or report" do
    with_payments do
      everyone_joins
      report(place(:marcus), by: users(:marcus))
      assert_not open?("student", at("09:20"))
      assert_equal "cant_disagree", refusal { write("student", time: at("09:20")) }.code
      answer(true, place(:marcus), time: at("09:30"))
      assert_not open?("student", at("09:40"))
      assert_empty charged
    end
  end

  test "a report of rain that waits for Daniel holds everybody's charge, so nobody can report their place until he answers" do
    everyone_joins
    travel_to(at("08:30")) { Weather::StudentReport.new(users(:marcus), place(:marcus), stopped_at: at("08:30"), now: at("08:30")).call }
    assert_equal [ false, false ], [ at("09:01"), at("09:20") ].map { open?("student", _1) }
    StudentWeatherReport.sole.update!(status: "declined", answered_at: at("09:30"))
    assert open?("student", at("09:31"))
  end

  test "a report Lisa took back during the class leaves her the 48 hours too" do
    everyone_joins
    report
    travel_to(at("08:30")) { NoShows::TakeBack.new(place, by: lisa, now: at("08:30")).call }
    assert_equal [ false, true, false ], [ at("08:59"), at("09:00"), t("2026-12-18 09:00") ].map { open?("student", _1) }
    assert_not open?("coach", at("09:00"))
  end

  test "reported after the class: nothing moves until staff decide, then S$50 goes back and only for her place" do
    with_payments do |fake|
      before = wallet_cents
      unreported
      all = { "Marcus" => 5000, "Priya" => 5000, "Chloe" => 5000 }
      write("student", "Nobody was at the court.")
      run_job(at("10:05"))
      travel_to(at("10:05")) { CardRefundsJob.perform_now }
      assert_equal [ all, [], 0 ], [ charged, fake.refunds.values, CardRefund.count ]
      assert_equal before + (2 * 4720), wallet_cents, "Daniel's pay for Chloe's place waits, and no other"

      assert_equal [ "Leave it as it is", "Give back 1 h (all of it): S$50 to Lisa's card", "Give back 30 min: S$25 to Lisa's card" ],
                   choices.values_at("unchanged", "refunded-60", "refunded-30")
      assert_not_includes choices.keys, "charged"
      decide("refunded-60")
      travel_to(at("15:01")) { CardRefundsJob.perform_now }
      assert_equal [ [ place.id, 5000 ] ], CardRefund.all.map { [ _1.card_payment.group_class_place_id, _1.amount_cents ] }
      assert_equal [ 5000 ], fake.refunds.values.map { _1[:amount_cents] }
      assert_equal [ all, before + (3 * 4720) - 5000 ], [ charged, wallet_cents ]
      assert_equal "HiCoach looked into it. S$50 goes back to your card. The bank can take some days to show it.", page("student").line
      assert_equal "HiCoach looked into it. S$50 goes back to Lisa's card and comes off your wallet.", page("coach").line
      assert_equal [ daniel, lisa ].map(&:id).sort, told("lesson_disagreement_decided").map { _1.first.id }.sort
      assert_equal "open", @class.reload.status, "the class isn't called off for the others"
    end
  end

  test "reported after the class and Daniel had come: staff leave it, and he has his S$47.20" do
    with_payments do
      before = wallet_cents
      unreported
      write("student")
      decide("unchanged")
      assert_equal [ 0, before + (3 * 4720) ], [ CardRefund.count, wallet_cents ]
      assert_equal "HiCoach looked into it and the class stays as it is.", page("student").line
    end
  end

  # Lisa's bank asked her to approve S$60, the most the place could cost, and its screen took the money (heard of at time)
  # where it should have held it. The class ended at S$50.
  def bank_took_it(airwallex, heard:)
    everyone_joins
    CardPayment.where(group_class_place: place).update_all(status: "released", settled_at: at("07:30"))
    intent = travel_to(at("07:40")) { Payments::ClassApproval.new(place, lisa, now: Time.current).start.fetch(:intent_id) }
    lisa.payment_cards.update_all(status: "replaced")
    run_job(at("09:01")) if heard > at("09:01")
    airwallex.intent_becomes(intent, "SUCCEEDED")
    travel_to(heard) { Payments::Sync.new(CardPayment.find_by!(intent_id: intent), now: Time.current).call }
    run_job(at("09:10"))
  end

  test "reported after the class, the bank took S$60 for it: staff give back S$50, and the other S$10 goes back by itself (M226)" do
    with_payments do |airwallex|
      before = wallet_cents
      bank_took_it(airwallex, heard: at("09:05"))
      assert_equal [ 6000, [ 1000 ] ], [ charged["Chloe"], CardRefund.pluck(:amount_cents) ]
      write("student")
      decide("refunded-60")
      assert_equal [ [ 1000, 5000 ], [] ], [ CardRefund.pluck(:amount_cents).sort, LeftOverPayment.open.to_a ]
      assert_equal before + (3 * 4720) - 5000, wallet_cents
    end
  end

  test "reported after the class, the bank took S$60 before it began: the S$10 goes back by itself, and staff give back the S$50" do
    with_payments do |airwallex|
      before = wallet_cents
      bank_took_it(airwallex, heard: at("07:45"))
      write("student")
      run_job(at("15:05"))
      assert_equal "Give back 1 h (all of it): S$50 to Lisa's card", choices(time: at("15:06"))["refunded-60"]
      decide("refunded-60", time: at("15:06"))
      assert_equal [ 6000, [ 1000, 5000 ], [] ], [ charged["Chloe"], CardRefund.pluck(:amount_cents).sort, LeftOverPayment.open.to_a ]
      assert_equal before + (3 * 4720) - 5000, wallet_cents
    end
  end

  # Lisa's card said no when the class ended.
  def unpaid_and_unreported
    everyone_joins
    CardPayment.where(group_class_place: place).update_all(status: "released", settled_at: at("08:30"))
    lisa.payment_cards.update_all(status: "replaced")
    run_job(at("09:01"))
  end

  test "reported after the class while she still owes it: she doesn't any more, and Daniel had nothing for it" do
    with_payments do |fake|
      before = wallet_cents
      unpaid_and_unreported
      write("student")
      assert_equal [ "Leave it as it is", "Give back 1 h (all of it): Lisa no longer owes S$50" ], choices.values
      assert_equal 5000, place.unpaid_charge.amount_cents
      decide("refunded-60")
      assert_equal [ UnpaidCharge::NOBODY, before + (2 * 4720) ], [ place.unpaid_charge.paid_to, wallet_cents ]
      assert_empty fake.refunds
      assert_equal "HiCoach looked into it. You don't owe anything for Chloe's place in this class any more.", page("student").line
    end
  end

  test "reported after the class, not paid, and HiCoach had paid Daniel for it: his S$47.20 comes off again" do
    with_payments do |fake|
      before = wallet_cents
      sums = -> { Coach::IncomeStatement.new(CoachProfile.find(coach.id), year: 2026).then { [ _1.paid, _1.fee, _1.received ] } }
      year = sums.call
      unpaid_and_unreported
      travel_to(at("09:30")) { Payments::Unpaid.cover(place.unpaid_charge, by: staff, now: Time.current) }
      assert_equal before + (3 * 4720), wallet_cents
      assert_equal [ 15_000, 840, 14_160 ], sums.call.zip(year).map { _1 - _2 }
      write("student")
      assert_equal before + (2 * 4720), wallet_cents, "it waits while HiCoach decides"
      decide("refunded-60")
      assert_equal [ UnpaidCharge::NOBODY, before + (2 * 4720) ], [ place.unpaid_charge.paid_to, wallet_cents ]
      assert_equal [ 10_000, 560, 9440 ], sums.call.zip(year).map { _1 - _2 }, "the yearly statement has the two others' places only"
      assert_empty fake.refunds
      assert_equal "HiCoach looked into it. Lisa no longer owes S$50 for Chloe's place in this class, so you aren't paid that. " \
                   "The S$47.20 HiCoach paid you comes off your wallet.", page("coach").line
    end
  end

  test "reported after the class, Daniel already paid out: the S$50 comes off what he earns next" do
    with_payments do
      unreported
      coach.coach_earnings.create!(source: "refund", amount_cents: -wallet_cents, earned_at: at("09:30"))
      write("student")
      decide("refunded-60")
      assert_equal [ [ 5000 ], -5000 ], [ CardRefund.pluck(:amount_cents), wallet_cents ]
    end
  end

  test "reported after the class: nothing goes back from here once the bank has the money, and while it only asks the refund waits" do
    with_payments do |airwallex|
      unreported
      before = wallet_cents
      dispute(place.card_payments.find_by!(status: "charged"), 5000).update!(stage: "CHARGEBACK")
      write("student", time: at("12:30"))
      assert_equal [ "unchanged" ], choices.keys
      assert_match(/disputed/, refused { decide("refunded-60") })
      write("student", on: place(:priya), by: users(:priya), time: at("12:30"))
      assert_includes choices(place(:priya)).keys, "refunded-60"
      place(:priya).card_payments.find_by!(status: "charged").card_disputes
                   .create!(airwallex_id: "dst_2", stage: "RFI", status: "REQUIRES_RESPONSE", amount_cents: 5000, opened_at: at("14:00"))
      decide("refunded-60", on: place(:priya))
      decide("unchanged")
      travel_to(at("16:00")) { CardRefundsJob.perform_now }
      assert_equal [ [ 5000, true ] ], CardRefund.all.map { [ _1.amount_cents, _1.waits_for_bank? ] }
      assert_empty airwallex.refunds
      assert_equal before - 5000, wallet_cents
    end
  end

  test "one student reports after the class: Marcus, who was in it too, keeps his own 48 hours, and Priya's place stays" do
    with_payments do
      unreported
      write("student")
      decide("refunded-60")
      assert open?("student", at("16:00"), on: place(:marcus))
      assert_nil place(:priya).disagreement
      write("student", on: place(:marcus), by: users(:marcus), time: at("16:00"))
      assert_equal "Marcus disagrees about this class. Send your side, then HiCoach decides. Your pay for it waits until then.",
                   page("coach", on: place(:marcus), time: at("16:05")).line
      decide("unchanged", on: place(:marcus), time: at("17:00"))
      assert_equal [ place.id ], CardRefund.all.map { _1.card_payment.group_class_place_id }
    end
  end

  test "Daniel can't call the class off once it is over, and ending the weekly class after it leaves her report" do
    with_payments do
      @class = travel_to(now) { create_class(starts_at: "2026-12-16T12:00:00+08:00", repeats: true) }
      everyone_joins
      run_job(at("13:01"))
      assert_equal "class_started", refusal { travel_to(at("13:30")) { GroupClasses::Cancel.new(coach, @class, scope: "this_class", reason: "other", now: at("13:30")).call } }.code
      write("student", time: at("14:00"))
      later = @class.group_class_series.group_classes.where(status: "open").where("starts_at > ?", @class.starts_at).order(:starts_at).first
      travel_to(at("14:30")) { GroupClasses::Cancel.new(coach, later, scope: "all_later", reason: "other", now: at("14:30")).call }
      assert_equal "open", @class.reload.status
      assert open?("student", at("14:45"), on: place(:marcus)), "ending the later weeks takes nobody's 48 hours"
      decide("refunded-60")
      assert_equal [ [ place.id, 5000 ] ], CardRefund.all.map { [ _1.card_payment.group_class_place_id, _1.amount_cents ] }
    end
  end

  test "what each side and staff read of a place reported after the class" do
    with_payments do
      unreported
      screen = ->(time) { GroupClasses::Page.new(GroupClass.find(@class.id), lisa, now: time) }
      coach_rows = ->(time) { travel_to(time) { GroupClasses::Details.call(GroupClass.find(@class.id), now: time)[:no_show_reports] } }
      assert_empty screen.(at("08:59")).disagree_buttons
      assert_equal [ [ "Report", "/home/classes/#{place.id}/disagree" ] ], screen.(at("09:05")).disagree_buttons.map { [ _1.label, _1.path ] }
      assert_empty screen.(t("2026-12-18 09:00")).disagree_buttons
      assert_empty coach_rows.(at("09:05"))
      write("student", "Nobody was at the court.")
      assert_empty screen.(at("10:05")).disagree_buttons
      assert_equal [ "Disagreement about Chloe's place" ], screen.(at("10:05")).disagreements.map { _1.page.title }
      row = coach_rows.(at("10:05")).sole
      assert_equal [ place.id, "Lisa reported a problem with Chloe's place after the class.", nil, "Send your side" ],
                   [ row[:id], row[:line], row[:answer_by_line], row.dig(:disagree, :label) ]
      write("student", on: place(:priya), by: users(:priya))
      assert_includes coach_rows.(at("10:05")).pluck(:line), "Priya reported a problem after the class."
      assert_equal [ "Disagreement opened by the student" ], Admin::LessonReports.place(place).map(&:what)
    end
  end

  # --- Evidence and staff ------------------------------------------------------------------------------

  test "only staff who approve payouts decide, and a dispute's evidence has what was written" do
    with_payments do
      held(agree: false)
      write("student", "Nobody was at the court.")
      other = User.create!(email: "ola@hicoach.app", name: "Ola Staff", roles: [ "admin" ], password: "correct-horse")
      StaffMember.create!(email: other.email, user: other, approves_payouts: false)
      assert_match(/Only staff named to approve payouts/, refused { decide("refunded-60", by: other) })
      decide("refunded-60")
      rows = Admin::LessonReports.place(place.reload)
      assert_equal [ "Coach didn't show up, reported by the student", "Disagreement opened by the student", "HiCoach's decision (Sam Staff)" ], rows.map(&:what)
      assert_equal [ "Nobody was at the court.", "The camera shows it." ], rows.last(2).map(&:text)
    end
  end
end
