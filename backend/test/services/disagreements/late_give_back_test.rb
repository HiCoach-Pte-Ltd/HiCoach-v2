require "test_helper"

# Staff give a lesson's money back after the 48 hours to report a problem, and HiCoach pays (Joshua, M124). Sarah Koh
# pays S$80 for her lesson with Daniel, Tue 15 Dec, 10:00 to 11:00 am; the 48 hours end on Thu 17 Dec, 11:00 am.
module Disagreements
  class LateGiveBackTest < ActiveJob::TestCase
    def sarah = users(:sarah_koh)
    def daniel = coach_profiles(:daniel)
    def wallet_cents = Coach::Wallet.available_cents(daniel, t("2027-01-31 10:00"))
    def line(side) = Page.new(lesson.reload, side: side, viewer: side == "coach" ? daniel.user : sarah, now: Time.current).line
    def refused(&) = assert_raises(Admin::Refused, &).message
    def told = Notification.where(kind: "lesson_disagreement_decided", lesson: lesson)

    def staff(approves: true)
      User.create!(email: "sam#{approves}@hicoach.app", name: "Sam Staff", roles: [ "admin" ], password: "correct-horse").tap do |user|
        StaffMember.create!(email: user.email, user: user, approves_payouts: approves)
      end
    end

    attr_reader :lesson

    def teach(credit: 0)
      travel_to t("2026-12-12 08:45")
      give_card(sarah)
      give_credit(sarah, credit) if credit.positive?
      @lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
      Payments::PlaceHold.new(lesson, now: Time.current).call if Payments::PlaceHold.due?(lesson, Time.current)
      travel_to t("2026-12-15 11:01")
      CardChargesJob.perform_now
    end

    def give_back(minutes, by: staff, words: "Daniel left at 10:30, and Sarah wrote to us on Friday.", at: "2026-12-18 09:00")
      travel_to t(at)
      LateGiveBack.new(Lesson.find(lesson.id), minutes: minutes, words: words, by: by, now: Time.current).call
    end

    def dispute(fake, cents = 8000, status = "REQUIRES_RESPONSE")
      fake.dispute_becomes("dst_1", intent_id: lesson.card_payments.sole.intent_id, stage: "CHARGEBACK", status: status, amount_cents: cents)
      Payments::Chargeback.new("dst_1", now: Time.current).call
    end

    # M124 with M231.
    test "the hour came back as credit and is used: only the distance charge goes back, and HiCoach pays it" do
      with_payments do |fake|
        travel_to t("2026-12-12 08:45")
        give_card(sarah)
        @lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"), surcharge_cents: 1000, surcharge_km: 5)
        travel_to t("2026-12-15 11:01")
        CardChargesJob.perform_now
        Waivers::Set.new(daniel, lesson.reload, minutes: 60, now: Time.current).call
        create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-22 10:00"), ends_at: t("2026-12-22 11:00"))
        before = wallet_cents
        give_back(60)
        CardRefundsJob.perform_now
        assert_equal [ [ 1000 ], before ], [ fake.refunds.values.map { _1[:amount_cents] }, wallet_cents ]
      end
    end

    # M124 with a bank's enquiry HiCoach accepted (#1320).
    test "HiCoach's own refund failed and one made at Airwallex for the bank's enquiry stands in for it: nothing comes off Daniel" do
      with_payments do |fake|
        teach
        before = wallet_cents
        fake.refuse_refund = true
        give_back(60)
        CardRefundsJob.perform_now
        fake.refuse_refund = false
        fake.dispute_becomes("dst_1", intent_id: lesson.card_payments.sole.intent_id, stage: "RFI", status: "ACCEPTED", amount_cents: 8000)
        Payments::Chargeback.new("dst_1", now: Time.current).call
        travel 1.hour
        made = fake.refund_in_web_app(lesson.card_payments.sole.intent_id, 8000)
        travel 1.hour
        Payments::Chargeback.new("dst_1", now: Time.current).record_refund([ made ], by: User.find_by!(email: "samtrue@hicoach.app"))
        assert_equal [ 8000, before ], [ CardDispute.sole.stands_in_cents, wallet_cents ]
        assert_equal "HiCoach looked into it. S$80 went back to Sarah's card. HiCoach pays it, so nothing came off your wallet.", line("coach")
      end
    end

    test "S$80 goes back to Sarah's card once, Daniel keeps his pay, and both read who pays" do
      with_payments do |fake|
        teach
        before = wallet_cents
        given = nil
        assert_enqueued_with(job: CardRefundsJob) { given = give_back(60) }
        2.times { CardRefundsJob.perform_now }

        assert_equal [ 8000 ], fake.refunds.values.map { _1[:amount_cents] }
        assert_equal before, wallet_cents
        assert_equal [ "refunded", 8000, 0 ], given.values_at(:outcome, :refunded_cents, :refunded_credit_minutes)
        assert_equal "HiCoach looked into it. S$80 goes back to your card. The bank can take some days to show it.", line("student")
        assert_equal "HiCoach looked into it. S$80 goes back to Sarah's card. HiCoach pays it, so nothing comes off your wallet.", line("coach")
        assert_equal [ daniel.user_id, sarah.id ].sort, told.map(&:user_id).sort
        assert_equal [ "Money given back" ], told.map { Push::Words.for(_1).title }.uniq

        # Nobody wrote anything, so only what staff typed is shown, and nobody can answer it.
        page = Page.new(lesson.reload, side: "coach", viewer: daniel.user, now: Time.current)
        assert_equal [ "Daniel left at 10:30, and Sarah wrote to us on Friday." ], page.messages.map(&:text)
        assert_not page.writable?

        assert_match(/decided on the Disagreements page already/, refused { give_back(60, by: given.decided_by) })
        assert_equal [ 1, 2 ], [ CardRefund.count, told.count ]
      end
    end

    test "somebody gave some of it back at Airwallex by hand: nothing more is sent and nobody is told, whatever it was" do
      with_payments do |fake|
        teach
        fake.refund_in_web_app(lesson.card_payments.sole.intent_id, 3000)
        assert_equal "S$30 of this payment already went back at Airwallex, so nothing is sent from here. If more has to go back, do that at Airwallex too.",
                     refused { give_back(60) }
        assert_equal [ 0, 0, 0 ], [ Disagreement.count, CardRefund.count, told.count ]
      end
    end

    test "Airwallex can't be asked: nothing is given back and nobody is told" do
      with_payments do |fake|
        teach
        fake.stub(:refunds_of, ->(_) { raise Payments::Unavailable }) { assert_raises(Payments::Unavailable) { give_back(60) } }
        assert_equal [ 0, 0, 0 ], [ Disagreement.count, CardRefund.count, told.count ]
      end
    end

    test "part of it goes back at the lesson's rate" do
      with_payments do
        teach
        assert_equal [ 4000, 30 ], give_back(30).values_at(:refunded_cents, :refunded_minutes)
      end
    end

    test "not while either side can still report it, nor by staff who don't approve payouts, nor without a reason" do
      with_payments do
        teach
        assert_match(/can still press Report, until Thu 17 Dec, 11:00 am/, refused { give_back(60, at: "2026-12-17 10:59") })
        assert_not LateGiveBack.shown?(lesson.reload, now: Time.current)
        assert_match(/Only staff named to approve payouts/, refused { give_back(60, by: staff(approves: false)) })
        assert_match(/Type why/, refused { give_back(60, by: User.find_by!(email: "samtrue@hicoach.app"), words: " ") })
        assert_match(/Pick how much/, refused { give_back(90, by: User.find_by!(email: "samtrue@hicoach.app")) })
        assert_equal [ 0, 0, 0 ], [ Disagreement.count, CardRefund.count, told.count ]
        assert LateGiveBack.shown?(lesson.reload, now: Time.current)
      end
    end

    test "a lesson paid half with credit gives back the card's half only, and none when its credit went back already" do
      with_payments do
        teach(credit: 30)
        assert_equal [ [ 30, "30 min (all of it): S$40 to Sarah's card" ] ], LateGiveBack.for(lesson.reload, now: t("2026-12-18 09:00")).choices.first(1)
        CreditBatch.create!(lesson: lesson, payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "waiver", minutes: 60, added_at: Time.current,
                            expires_on: Date.new(2027, 12, 15))
        assert_match(/got credit back for it already/, refused { give_back(30) })
        assert_equal 0, CardRefund.count
      end
    end

    test "a lesson paid only with credit has no money to give back" do
      with_payments do
        teach(credit: 60)
        assert_not LateGiveBack.shown?(lesson.reload, now: t("2026-12-18 09:00"))
        assert_match(/No card was charged/, refused { give_back(60) })
      end
    end

    test "money the student's bank has taken back is never given back a second time" do
      with_payments do |fake|
        teach
        dispute(fake)
        refused { give_back(60) }
        assert_equal 0, CardRefund.count
      end
    end

    test "the bank takes S$80 after HiCoach gave it back: it comes off Daniel as any dispute does, and staff see it twice" do
      with_payments do |fake|
        teach
        before = wallet_cents
        give_back(60)
        CardRefundsJob.perform_now
        disputed = dispute(fake)
        assert_equal before - 8000, wallet_cents
        assert_match(/S\$80 of this payment was already refunded to the card, so the student gets S\$160 back/, Payments::Chargeback.note(disputed.reload))
      end
    end

    test "HiCoach pays S$40 itself, S$40 more goes back for the bank's enquiry, and the bank takes that S$40 too: S$40 comes off Daniel" do
      with_payments do |fake|
        teach
        before = wallet_cents
        give_back(30)
        CardRefundsJob.perform_now
        CardRefund.sole.then { fake.refund_becomes(_1.airwallex_id, "ACCEPTED") }
        travel 1.hour
        CardRefundsJob.perform_now
        intent = lesson.card_payments.sole.intent_id
        bank = lambda do |id, stage, status|
          fake.dispute_becomes(id, intent_id: intent, stage: stage, status: status, amount_cents: 4000)
          Payments::Chargeback.new(id, now: Time.current).call
        end
        bank.("dst_1", "RFI", "ACCEPTED")
        travel 1.hour
        made = fake.refund_in_web_app(intent, 4000)
        travel 1.hour
        Payments::Chargeback.new("dst_1", now: Time.current).record_refund([ made ], by: User.find_by!(email: "samtrue@hicoach.app"))
        assert_equal before - 4000, wallet_cents
        taken = bank.("dst_2", "CHARGEBACK", "REQUIRES_RESPONSE")
        assert_equal before - 4000, wallet_cents
        assert_equal "nothing more off the coach's wallet; HiCoach bears S$40; HiCoach refunded S$40 for the bank's enquiry too: ask Airwallex whether the bank gives it back",
                     Payments::Chargeback.note(taken.reload)
        bank.("dst_2", "CHARGEBACK", "WON")
        assert_equal before - 4000, wallet_cents
      end
    end

    test "the bank takes the payment before HiCoach's own refund is sent: staff read that it isn't, and it is never sent" do
      with_payments do |fake|
        teach
        before = wallet_cents
        give_back(60)
        dispute(fake)
        assert_equal "off the coach's wallet; S$80 that HiCoach gave back isn't sent yet: look here again in 10 minutes",
                     Payments::Chargeback.note(CardDispute.sole)
        CardRefundsJob.perform_now
        assert_equal [ {}, before - 8000 ], [ fake.refunds, wallet_cents ]
        assert_equal "off the coach's wallet; HiCoach's own refund of S$80 didn't go through: don't send it again", Payments::Chargeback.note(CardDispute.sole)
      end
    end

    # S$90 was taken for it, S$10 of that for an earlier place, which goes back to her card (Joshua, M126).
    def with_distance_back(fake)
      teach
      payment = lesson.card_payments.sole
      fake.captured << [ payment.intent_id, 1000 ]
      payment.update!(charged_cents: 9000)
      LeftOverPayment.record(payment, 1000, LeftOverPayment::OTHER_PLACE)
      give_back(60)
    end

    test "S$80 and S$10 are still to go back and the bank gives S$5: it comes off one of them only, whichever is asked about first" do
      with_payments do |fake|
        with_distance_back(fake)
        dispute(fake, 500, "LOST")
        distance = LeftOverPayment.sole.card_refund
        earned = CardRefund.where.not(id: distance.id).sole
        assert_equal %w[starting starting], [ distance.status, earned.status ]
        assert_nil Payments::Chargeback.why_no_refund(distance)
        assert_equal "The bank gave Sarah S$5 of this payment back. S$75 of the S$80 is still Sarah's, so settle that by hand.", Payments::Chargeback.why_no_refund(earned)
        2.times { CardRefundsJob.perform_now }
        assert_equal %w[sent failed], [ distance.reload.status, earned.reload.status ]
        assert_equal [ 1000 ], fake.refunds.values.map { _1[:amount_cents] }
      end
    end

    # What HiCoach refunded in Airwallex's web app for the bank's enquiry, of S$90 with S$10 for distance => what the coach bears.
    { 8000 => 8000, 9000 => 8000 }.each do |refunded, borne|
      test "the distance charge's refund failed, and #{refunded} cents are refunded for the bank's enquiry: it was never off Daniel's wallet, so he bears #{borne}" do
        with_payments do |fake|
          teach
          payment = lesson.card_payments.sole
          fake.captured << [ payment.intent_id, 1000 ]
          payment.update!(charged_cents: 9000)
          LeftOverPayment.record(payment, 1000, LeftOverPayment::OTHER_PLACE)
          fake.refuse_refund = true
          CardRefundsJob.perform_now
          assert_equal "failed", CardRefund.sole.status
          before = wallet_cents

          fake.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "RFI", status: "ACCEPTED", amount_cents: 9000)
          Payments::Chargeback.new("dst_1", now: Time.current).call
          travel 2.hours
          fake.refuse_refund = false
          made = fake.refund_in_web_app(payment.intent_id, refunded)
          recorded = Payments::Chargeback.new("dst_1", now: Time.current).record_refund([ made ], by: staff)
          assert_equal [ refunded, 0, borne ], [ recorded.refunded_cents, recorded.stood_in_cents, before - wallet_cents ]
        end
      end
    end

    test "all S$80 is refunded for an enquiry about S$50, and the bank takes the S$50 too: Daniel gives back S$80, not less" do
      with_payments do |fake|
        teach
        payment = lesson.card_payments.sole
        before = wallet_cents
        fake.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "RFI", status: "ACCEPTED", amount_cents: 5000)
        Payments::Chargeback.new("dst_1", now: Time.current).call
        travel 2.hours
        made = fake.refund_in_web_app(payment.intent_id, 8000)
        Payments::Chargeback.new("dst_1", now: Time.current).record_refund([ made ], by: staff)
        refunded = before - wallet_cents
        travel 1.day
        fake.dispute_becomes("dst_2", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "LOST", amount_cents: 5000)
        Payments::Chargeback.new("dst_2", now: Time.current).call
        assert_equal [ 8000, 8000 ], [ refunded, before - wallet_cents ]
      end
    end

    test "the S$10 distance charge went back too, and the bank takes all S$90: Daniel gives back his S$80 and never the S$10" do
      with_payments do |fake|
        with_distance_back(fake)
        before = wallet_cents
        CardRefundsJob.perform_now
        assert_equal [ 1000, 8000 ], fake.refunds.values.map { _1[:amount_cents] }.sort
        disputed = dispute(fake, 9000)
        assert_equal before - 8000, wallet_cents
        assert_match(/S\$90 of this payment was already refunded to the card, so the student gets S\$180 back/, Payments::Chargeback.note(disputed.reload))
      end
    end

    test "both refunds failed and the bank takes all S$90: only the S$80 is called HiCoach's own, and neither is sent any more" do
      with_payments do |fake|
        with_distance_back(fake)
        fake.refuse_refund = true
        CardRefundsJob.perform_now
        assert_equal %w[failed failed], CardRefund.pluck(:status)
        assert_equal "S$80 of it off the coach's wallet; HiCoach bears S$10; HiCoach's own refund of S$80 didn't go through: don't send it again",
                     Payments::Chargeback.note(dispute(fake, 9000).reload)
        dispute(fake, 9000, "LOST")
        assert_equal [ true, true ], CardRefund.all.map { Payments::Chargeback.why_no_refund(_1).end_with?("isn't sent any more.") }
      end
    end

    test "a refund HiCoach paid that failed isn't sent again once the bank has given the money back" do
      with_payments do |fake|
        teach
        fake.refuse_refund = true
        give_back(60)
        CardRefundsJob.perform_now
        assert_equal "failed", CardRefund.sole.status
        assert_equal "off the coach's wallet; HiCoach's own refund of S$80 didn't go through: don't send it again",
                     Payments::Chargeback.note(dispute(fake).reload)
        fake.dispute_becomes("dst_1", intent_id: lesson.card_payments.sole.intent_id, stage: "CHARGEBACK", status: "LOST", amount_cents: 8000)
        Payments::Chargeback.new("dst_1", now: Time.current).call
        assert_equal "The bank gave Sarah S$80 of this payment back, so the S$80 isn't sent any more.", Payments::Chargeback.why_no_refund(CardRefund.sole)
      end
    end

    test "both refunds failed and the bank gives S$30 of the S$90 back: it counts once, so Sarah is short of nothing" do
      with_payments do |fake|
        with_distance_back(fake)
        fake.refuse_refund = true
        CardRefundsJob.perform_now
        dispute(fake, 3000, "LOST")
        distance = LeftOverPayment.sole.card_refund
        assert_equal "The bank gave Sarah S$30 of this payment back. S$50 of the S$80 is still Sarah's, so settle that by hand.",
                     Payments::Chargeback.why_no_refund(CardRefund.where.not(id: distance.id).sole)
        assert_nil Payments::Chargeback.why_no_refund(distance), "the S$10 can still go to the card"

        dispute(fake, 8500, "LOST")
        assert_equal "The bank gave Sarah S$85 of this payment back. S$5 of the S$10 is still Sarah's, so settle that by hand.", Payments::Chargeback.why_no_refund(distance.reload)
      end
    end

    test "the bank had S$10 of the S$90, staff gave Sarah the other S$70 of the S$80, and the dispute is won: that S$10 is on their list again beside the distance charge" do
      with_payments do |fake|
        with_distance_back(fake)
        fake.refuse_refund = true
        CardRefundsJob.perform_now
        travel 1.hour
        dispute(fake, 1000, "LOST")
        travel 1.hour
        Payments::SendRefund.by_hand!(CardRefund.find_by!(amount_cents: 8000), note: "S$70 by PayNow", hicoach_paid_cents: 7000, by: User.find_by!(email: "samtrue@hicoach.app"), now: Time.current)
        assert_equal [ 1000 ], CardRefund.waiting_for_staff.pluck(:amount_cents)
        travel 1.hour
        assert_equal 1, capture_error_reports(Payments::Chargeback::CameBack) { dispute(fake, 1000, "WON") }.size
        assert_equal [ 1000, 1000 ], CardRefund.waiting_for_staff.pluck(:amount_cents)
        assert_equal 9000, CardRefund.sum(:amount_cents)
      end
    end

    test "staff gave Sarah all of the S$80, and then the bank takes S$40: that covers the distance charge, which isn't sent too" do
      with_payments do |fake|
        with_distance_back(fake)
        fake.refuse_refund = true
        CardRefundsJob.perform_now
        earned, distance = CardRefund.order(amount_cents: :desc).to_a
        travel 1.hour
        Payments::SendRefund.by_hand!(earned, note: "S$80 by PayNow", hicoach_paid_cents: 8000, by: User.find_by!(email: "samtrue@hicoach.app"), now: Time.current)
        travel 1.hour
        dispute(fake, 4000, "LOST")
        assert_equal "The bank gave Sarah S$40 of this payment back, so the S$10 isn't sent any more.", Payments::Chargeback.why_no_refund(distance.reload)
      end
    end

    test "the bank had S$4 of the S$10 distance charge, staff gave the other S$6, and the dispute is won: the S$4 waits, and is no part of what was earned" do
      with_payments do |fake|
        with_distance_back(fake)
        fake.refuse_refund = true
        CardRefundsJob.perform_now
        travel 1.hour
        dispute(fake, 8400, "LOST")
        travel 1.hour
        staff = User.find_by!(email: "samtrue@hicoach.app")
        CardRefund.order(:amount_cents).zip([ 600, 0 ]).each do |refund, paid|
          Payments::SendRefund.by_hand!(refund, note: "The rest by PayNow", hicoach_paid_cents: paid, by: staff, now: Time.current)
        end
        travel 1.hour
        assert_equal 1, capture_error_reports(Payments::Chargeback::CameBack) { dispute(fake, 8400, "WON") }.size
        assert_equal [ 400, 8000 ], CardRefund.waiting_for_staff.pluck(:amount_cents).sort
        payment = CardPayment.find(lesson.card_payments.sole.id)
        assert_equal [ 8000 ], payment.earned_refunds.map(&:amount_cents)
        assert_equal 400, payment.left_over_payment.card_refund.amount_cents

        fake.refuse_refund = false
        Payments::SendRefund.again!(payment.left_over_payment.card_refund, by: staff)
        2.times { CardRefundsJob.perform_now }
        assert_equal [ 400 ], fake.refunds.values.map { _1[:amount_cents] }
      end
    end

    # What the bank takes, the minutes HiCoach gave back => what of that refund the bank then had.
    { [ 8000, 30 ] => 4000, [ 8000, 60 ] => 8000, [ 3000, 30 ] => 3000, [ 6000, 30 ] => 4000 }.each do |(takes, minutes), had|
      test "staff settle HiCoach's own refund for #{minutes} minutes because the bank took #{takes} cents, and the dispute is won: #{had} is on their list again" do
        with_payments do |fake|
          teach
          before = wallet_cents
          fake.refuse_refund = true
          give_back(minutes)
          CardRefundsJob.perform_now
          refund = CardRefund.sole
          bank = lambda do |status|
            travel 1.hour
            fake.dispute_becomes("dst_1", intent_id: lesson.card_payments.sole.intent_id, stage: "CHARGEBACK", status: status, amount_cents: takes)
            capture_error_reports(Payments::Chargeback::CameBack) { Payments::Chargeback.new("dst_1", now: Time.current).call }.size
          end
          assert_equal 0, bank.("LOST")
          travel 1.hour
          Payments::SendRefund.by_hand!(refund, note: "The bank gave it back", hicoach_paid_cents: (minutes * 8000 / 60) - had, by: User.find_by!(email: "samtrue@hicoach.app"), now: Time.current)
          assert_empty CardRefund.waiting_for_staff

          assert_equal [ 1, 0 ], [ bank.("WON"), bank.("WON") ]
          assert_equal [ had ], CardRefund.waiting_for_staff.pluck(:amount_cents)
          # Listed only: Daniel has all of his pay back, and nothing is sent until staff press.
          assert_equal [ before, minutes * 8000 / 60, 0 ], [ wallet_cents, CardRefund.sum(:amount_cents), fake.refunds.size ]
        end
      end
    end

    test "HiCoach's refund that failed, or that staff settled by hand: Daniel's lesson never says it is off his wallet" do
      with_payments do |fake|
        teach
        before = wallet_cents
        fake.refuse_refund = true
        give_back(60)
        CardRefundsJob.perform_now
        note = -> { Coach::LessonDetails.new(daniel, Lesson.find(lesson.id), now: Time.current).call[:payment][:note] }
        assert_equal "S$80 couldn't be sent back to Sarah's card.", note.call

        CardRefund.sole.update!(failure_reason: "S$80 #{CardRefund::BACK_BY_HAND}")
        assert_equal "S$80 isn't sent to Sarah's card #{CardRefund::FOR_NOW}.", note.call

        CardRefund.sole.update!(settled_at: Time.current, settled_by: User.find_by!(email: "samtrue@hicoach.app"))
        assert_equal "HiCoach settled S$80 for Sarah another way.", note.call
        assert_equal before, wallet_cents

        # Money that did come off the coach still says so.
        lesson.disagreement.update!(side: "student")
        assert_equal "HiCoach settled S$80 for Sarah another way. It stays off your wallet.", note.call
      end
    end
  end
end
