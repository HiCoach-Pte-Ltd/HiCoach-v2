require "test_helper"

# HiCoach's decisions that move money (spec, "Weather reports, coach no-show and contests", Joshua,
# 11 Dec 2026). Sarah Koh pays for her own lesson with Daniel, Tue 15 Dec, 10:00 to 11:00 am, S$80;
# Daniel received S$76.12 of it.
module Disagreements
  class MoneyTest < ActiveJob::TestCase
    def sarah = users(:sarah_koh)
    def daniel = coach_profiles(:daniel)
    # Long after every pending day, so what the wallet holds then is the whole of it.
    def wallet_cents = Coach::Wallet.available_cents(daniel, t("2027-01-31 10:00"))
    def wallet(at) = Coach::Wallet.new(daniel, now: t(at)).call
    def credit_left = Credits.balance(payer_id: sarah.id, coach_profile_id: daniel.id, sport_id: sports(:tennis).id, now: Time.current).minutes
    def line(side) = Page.new(lesson.reload, side: side, viewer: side == "coach" ? daniel.user : sarah, now: Time.current).line

    # "Price and payment" on Daniel's lesson screen: the line and the note under it.
    def coach_payment = Coach::LessonDetails.new(daniel, Lesson.find(lesson.id), now: Time.current).call[:payment].values_at(:line, :note)

    def staff
      @staff ||= User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: [ "admin" ], password: "correct-horse").tap do |user|
        StaffMember.create!(email: user.email, user: user, approves_payouts: true)
      end
    end

    attr_reader :lesson

    def book(credit: 0, **attributes)
      travel_to t("2026-12-12 08:45")
      give_card(sarah) if sarah.payment_cards.empty?
      give_credit(sarah, credit) if credit.positive?
      @lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"), **attributes)
    end

    # The lesson goes ahead and is charged at its end, as CardChargesJob does.
    def teach(**attributes)
      book(**attributes)
      Payments::PlaceHold.new(lesson, now: Time.current).call if Payments::PlaceHold.due?(lesson, Time.current)
      travel_to t("2026-12-15 11:01")
      CardChargesJob.perform_now
      lesson.reload
    end

    def make_up(amount, reason: "Half was meant.", by: staff)
      MakeUp.new(@disagreement.reload, by: by, now: Time.current).call(amount: amount, reason: reason)
    end

    test "S$80 went back where S$40 was meant: HiCoach makes up the S$40, and the coach has what S$40 back would have left" do
      with_payments do
        before = wallet_cents
        teach
        disagree
        decide("refunded-60")
        assert_equal before - 388, wallet_cents

        make_up("40")
        # S$76.12 for the lesson, less S$40.
        assert_equal before + 3612, wallet_cents
        entry = daniel.coach_earnings.find_by!(source: "refund_made_up")
        assert_equal [ 4000, lesson.id, "Paid by HiCoach, too much was given back, Sarah Koh" ],
                     [ entry.amount_cents, entry.lesson_id, Coach::Wallet.new(daniel, now: Time.current).title(entry) ]
        assert_equal [ 4000, "Half was meant.", staff, Time.current ], @disagreement.reload.then { [ _1.made_up_cents, _1.made_up_reason, _1.made_up_by, _1.made_up_at ] }
        assert_equal 8000, lesson.card_payments.sole.card_refunds.sole.amount_cents
        assert_equal "S$40 was paid to Daniel for this already.", refused { make_up("40") }
        assert_equal before + 3612, wallet_cents
        assert_equal [ [ daniel.user, "HiCoach has paid you", "Too much was given back for the lesson on Tue 15 Dec, 10:00 am. HiCoach has paid you S$40 for it." ] ],
                     Notification.where(kind: "lesson_paid_later").map { [ _1.user, _1.title, _1.body ] }
      end
    end

    test "a notice about it that fails doesn't undo what HiCoach made up" do
      with_payments do
        teach
        disagree
        decide("refunded-60")
        Notify.stub(:record, ->(**) { raise "no notices today" }) { make_up("40") }
        assert_equal 4000, @disagreement.reload.made_up_cents
      end
    end

    test "after it is made up, the bank taking the whole payment leaves the coach as if S$40 had gone back" do
      with_payments do |fake|
        staff
        left = [ [ "refunded-30", nil ], [ "refunded-60", "40" ], [ "refunded-45", "20" ] ].map do |choice, made_up|
          ActiveRecord::Base.transaction do
            before = wallet_cents
            teach
            disagree
            decide(choice)
            make_up(made_up) if made_up
            fake.dispute_becomes("dst_#{choice}", intent_id: lesson.card_payments.sole.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE",
                                                  amount_cents: 8000, respond_by: 5.days.from_now)
            Payments::Chargeback.new("dst_#{choice}", now: Time.current).call
            @change = wallet_cents - before
            raise ActiveRecord::Rollback
          end
          @change
        end
        # S$76.12 for the lesson, less the S$80 the student paid.
        assert_equal [ -388, -388, -388 ], left
      end
    end

    test "made up, then the refund fails and the bank gives the student money: they never get more than the S$80 they paid" do
      with_payments do |fake|
        staff
        # The refund, what is made up, what the bank gives, and what is then still the student's of the refund.
        [ [ "refunded-60", "40", 8000, "The bank gave Sarah S$80 of this payment back, so the S$80 isn't sent any more." ],
          [ "refunded-60", "40", 4000, "The bank gave Sarah S$40 of this payment back. S$40 of the S$80 is still Sarah's, so settle that by hand." ],
          [ "refunded-60", "40", 2000, "The bank gave Sarah S$20 of this payment back. S$60 of the S$80 is still Sarah's, so settle that by hand." ],
          # The bank's S$40 and the refund of S$40 are the S$80 they paid.
          [ "refunded-30", "40", 4000, nil ] ].each do |choice, made_up, bank, says|
          ActiveRecord::Base.transaction do
            teach
            disagree
            decide(choice)
            CardRefundsJob.perform_now
            make_up(made_up)
            fake.refund_becomes(refund.airwallex_id, "FAILED", failure_reason: "closed")
            CardRefundsJob.perform_now
            fake.dispute_becomes("dst_1", intent_id: lesson.card_payments.sole.intent_id, stage: "CHARGEBACK", status: "LOST", amount_cents: bank)
            dispute = Payments::Chargeback.new("dst_1", now: Time.current).call
            assert_equal [ "failed", says ], [ refund.status, Payments::Chargeback.why_no_refund(CardRefund.find(refund.id)) ].map { _1&.gsub("\u00A0", " ") }, "#{choice}, #{bank}"
            assert_no_match(/still the student's/, Payments::Chargeback.note(CardDispute.find(dispute.id))) if bank == 8000
            raise ActiveRecord::Rollback
          end
        end
      end
    end

    test "made up, then the refund fails and is made at Airwallex for the bank's enquiry instead: S$80 is off the coach, as if S$40 had been sent back" do
      with_payments do |fake|
        before = wallet_cents
        refund_failed_after(fake, "refunded-60", "40")
        assert_equal before + 7612 - 4000, wallet_cents
        dispute = refunded_for_enquiry(fake, 8000)
        # S$76.12 for the lesson, less the S$80 that Sarah has.
        assert_equal before - 388, wallet_cents
        assert_equal 8000, dispute.stands_in_cents, "none of it is still Sarah's"
        assert_match(/check that Sarah got it|Sarah already got all of this payment back/i, Payments::Chargeback.why_no_refund(CardRefund.find(refund.id)))
        assert_match(/\AHiCoach looked into it. S\$80 went back to your card./, line("student"))
      end
    end

    test "the same with parts of it, and when the bank goes on: the coach has what the right refund would have left" do
      with_payments do |fake|
        staff
        # What was sent, what HiCoach made up of it, and what should have been sent.
        [ [ "refunded-60", "40", "refunded-30" ], [ "refunded-45", "20", "refunded-30" ] ].each do |sent, made_up, right|
          [ [ 8000 ], [ 2000 ], [ 2000, 6000 ] ].each do |enquiry|
            left = [ [ sent, made_up ], [ right, nil ] ].map do |choice, up|
              after = nil
              ActiveRecord::Base.transaction do
                before = wallet_cents
                refund_failed_after(fake, choice, up)
                enquiry.each { refunded_for_enquiry(fake, _1) }
                after = [ wallet_cents - before ]
                %w[LOST WON].each do |status|
                  fake.dispute_becomes("dst_1", intent_id: lesson.card_payments.sole.intent_id, stage: "DISPUTE", status: status, amount_cents: 8000)
                  2.times { Payments::Chargeback.new("dst_1", now: Time.current).call }
                  after << wallet_cents - before
                end
                raise ActiveRecord::Rollback
              end
              after
            end
            assert_equal left.last, left.first, "#{sent}, S$#{made_up} made up, #{enquiry} for the enquiry"
          end
        end
      end
    end

    # Staff gave it back, HiCoach made up a part (up), and only then did the card's side turn the refund down.
    def refund_failed_after(fake, choice, up)
      teach
      disagree
      decide(choice)
      CardRefundsJob.perform_now
      make_up(up) if up
      fake.refund_becomes(refund.airwallex_id, "FAILED", failure_reason: "closed")
      CardRefundsJob.perform_now
      assert_equal "failed", refund.status
    end

    # The bank asks about the S$80, HiCoach accepts, and staff refund cents of it in Airwallex's web app and record that.
    def refunded_for_enquiry(fake, cents)
      intent = lesson.card_payments.sole.intent_id
      fake.dispute_becomes("dst_1", intent_id: intent, stage: "RFI", status: "ACCEPTED", amount_cents: 8000)
      Payments::Chargeback.new("dst_1", now: Time.current).call
      travel 1.minute
      made = fake.refund_in_web_app(intent, cents)
      Payments::Chargeback.new("dst_1", now: Time.current).record_refund([ made ], by: staff)
    end

    test "a distance charge that couldn't be sent back is no part of what came off the coach, before or after HiCoach makes some up" do
      with_payments do |fake|
        teach
        payment = lesson.card_payments.sole
        fake.captured << [ payment.intent_id, 3500 ]
        payment.update!(charged_cents: 11_500)
        LeftOverPayment.record(payment, 3500, LeftOverPayment::OTHER_PLACE)
        disagree
        decide("refunded-60")
        CardRefundsJob.perform_now
        distance = LeftOverPayment.sole.card_refund
        distance.update!(status: "failed")
        make_up("40")
        assert_equal 4000, @disagreement.reload.made_up_cents

        fake.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "LOST", amount_cents: 3000)
        Payments::Chargeback.new("dst_1", now: Time.current).call
        # Sarah paid S$115, and has the S$80 and the bank's S$30.
        assert_equal "The bank gave Sarah S$30 of this payment back. S$5 of the S$35 is still Sarah's, so settle that by hand.",
                     Payments::Chargeback.why_no_refund(CardRefund.find(distance.id))
      end
    end

    test "nothing is made up without a decision that took it, for more than it took, by other staff, or while the bank has the payment" do
      with_payments do |fake|
        teach
        disagree
        assert_equal "Nothing came off Daniel's wallet for this lesson, so there is nothing to make up.", refused { make_up("40") }
        decide("refunded-30")
        assert_equal "S$40 came off Daniel's wallet for this lesson. Type that much or less.", refused { make_up("40.01") }
        [ "", "0", "-5", "4,0", "1e3" ].each { |typed| assert_equal "The amount is in dollars, like 40 or 40.50.", refused { make_up(typed) } }
        assert_equal "Type what went wrong, in up to 1,000 characters. Only staff read it.", refused { make_up("10", reason: " ") }
        assert_match(/Only staff named to approve payouts/, refused { make_up("10", by: users(:priya)) })

        refund = lesson.card_payments.sole.card_refunds.sole
        refund.update!(status: "failed")
        assert_match(/Settle the refund first/, refused { make_up("10") })
        refund.update!(status: "done")
        CardDispute.create!(card_payment: lesson.card_payments.sole, airwallex_id: "dst_open", stage: "RFI", status: "REQUIRES_RESPONSE", amount_cents: 8000,
                            reason: "FRAUDULENT", respond_by: 5.days.from_now, opened_at: Time.current)
        assert_match(/See Disputes/, refused { make_up("10") })
        assert_equal 0, @disagreement.reload.made_up_cents
      end
    end

    test "nothing can be given back while a late cancellation is still to be charged; once it is, it can" do
      with_payments do
        book
        Payments::PlaceHold.new(lesson, now: Time.current).call
        travel_to t("2026-12-15 08:00")
        Payments::ReleaseHold.new(lesson.card_payments.sole, now: Time.current).call
        Cancellation.create!(lesson: lesson, reason: "student", inside_window: true, cancelled_at: Time.current)
        lesson.update!(status: "cancelled")
        assert_match(/isn't charged yet/, GiveBack.new(lesson.reload, now: Time.current).problem)

        CardChargesJob.perform_now
        assert_nil GiveBack.new(Lesson.find(lesson.id), now: Time.current).problem
      end
    end

    test "a lesson moved from the old app says why nothing can go back from here" do
      book
      lesson.update!(status: "completed", paid_in_old_app: true)
      travel_to t("2026-12-15 12:00")
      problem = -> { GiveBack.new(Lesson.find(lesson.id), now: Time.current).problem }
      assert_equal "Sarah paid for this lesson in the old app, so nothing can go back from here. Give a card payment back in Stripe yourself.", problem.call
      lesson.update!(paid_in_old_app: false)
      assert_equal "This lesson wasn't paid for in the old app, so there is nothing to give back.", problem.call
    end

    def disagree(side: "student", at: "2026-12-15 12:00")
      travel_to t(at)
      @disagreement = Write.new(lesson.reload, user: side == "coach" ? daniel.user : sarah, side: side, text: "It was half the time.", now: Time.current).call
    end

    def choices = Decide.choices(@disagreement.reload, now: Time.current).to_h(&:reverse)

    def decide(choice, at: "2026-12-15 15:00")
      travel_to t(at)
      Decide.new(@disagreement.reload, choice: choice, decision: "The photos show it.", by: staff, now: Time.current).call
    end

    def refused(&) = assert_raises(Admin::Refused, &).message
    def refund = lesson.card_payments.find_by!(status: "charged").card_refunds.sole

    test "for Sarah, all of it: S$80 goes back to the card and comes off Daniel's wallet, the fee with it" do
      with_payments do |fake|
        before = wallet_cents
        teach
        disagree
        assert_equal "Give back 1 h (all of it): S$80 to Sarah's card", choices["refunded-60"]
        assert_enqueued_with(job: CardRefundsJob) { decide("refunded-60") }

        assert_equal [ [ 8000, "starting" ], before - 388 ], [ [ refund.amount_cents, refund.status ], wallet_cents ]
        assert_equal [ -8000, "refund" ], lesson.coach_profile.coach_earnings.where(lesson: lesson).order(:amount_cents).first.then { [ _1.amount_cents, _1.source ] }
        assert_equal "HiCoach looked into it. S$80 goes back to your card. The bank can take some days to show it.", line("student")
        assert_equal "HiCoach looked into it. S$80 goes back to Sarah's card and comes off your wallet.", line("coach")
        assert_equal [ "S$80 charged to Sarah's card", "S$80 is going back to Sarah's card." ], coach_payment
        told = Notification.where(kind: "lesson_disagreement_decided", lesson: lesson)
        assert_equal [ daniel.user_id, sarah.id ].sort, told.map(&:user_id).sort
        assert_equal [ "refunded", 8000, 0 ], told.first.data.values_at("outcome", "refunded_cents", "refunded_credit_minutes")

        CardRefundsJob.perform_now
        id, sent = fake.refunds.sole
        assert_equal [ lesson.card_payments.sole.intent_id, 8000 ], sent.values_at(:intent_id, :amount_cents)
        assert_equal [ "sent", id, "RECEIVED" ], refund.then { [ _1.status, _1.airwallex_id, _1.airwallex_status ] }
        fake.refund_becomes(id, "ACCEPTED")
        2.times { CardRefundsJob.perform_now }
        assert_equal [ "done", 1 ], [ refund.status, fake.refunds.size ]
        assert_equal [ "S$80 charged to Sarah's card", "S$80 went back to Sarah's card." ], coach_payment
      end
    end

    test "decided within the 48 hours, it waits with the lesson's own pay, and the wallet says what comes off" do
      with_payments do
        teach
        disagree
        available = Coach::Wallet.available_cents(daniel, t("2026-12-15 15:00"))
        decide("refunded-60")
        shown = wallet("2026-12-15 15:00")
        assert_equal available, shown[:available_cents]
        assert_includes shown[:pending].pluck(:line), "S$3.88 comes off on Thu 17 Dec"
        assert_includes shown[:earnings].pluck(:title), "HiCoach's decision, Sarah Koh"
        assert_equal available - 388, Coach::Wallet.available_cents(daniel, t("2026-12-17 11:00"))
      end
    end

    test "decided later, it comes off a withdrawal not paid yet, and an empty wallet owes it" do
      with_payments do
        teach
        disagree
        travel_to t("2026-12-18 09:00")
        # The lesson's own S$76.12 waits for the decision, so it isn't in the withdrawal.
        taken = Coach::Wallet.available_cents(daniel, Time.current)
        withdrawal = daniel.withdrawals.create!(amount_cents: taken, status: "requested", requested_at: Time.current, paid_on: Date.new(2026, 12, 20))
        decide("refunded-60", at: "2026-12-18 10:00")
        assert_equal [ taken - 388, 388 ], withdrawal.reload.then { [ _1.amount_cents, _1.reduced_cents ] }
        assert_includes wallet("2026-12-18 10:00")[:withdrawals].first[:line], ", less S$3.88 for a payment a student gets back"
      end
    end

    test "half of it: S$40 each way, and Daniel keeps the rest" do
      with_payments do
        before = wallet_cents
        teach
        disagree
        assert_equal "Give back 30 min: S$40 to Sarah's card", choices["refunded-30"]
        decide("refunded-30")
        assert_equal [ 4000, before + 3612 ], [ refund.amount_cents, wallet_cents ]
      end
    end

    # Spec, "Promo codes": Daniel's 50% code took S$40 off, so S$40 was charged.
    test "a lesson a promo code came off: what goes back is the price after the code, never more than was charged" do
      with_payments do
        code = PromoCode.create!(code: "SUMMER10", coach_profile: daniel, percent_off: 50)
        teach(promo_code: code, surcharge_cents: 1000, surcharge_km: 5)
        assert_equal 5000, lesson.card_payments.find_by!(status: "charged").charged_cents
        disagree
        assert_equal [ "Give back 30 min: S$20 to Sarah's card", "Give back 1 h (all of it): S$50 to Sarah's card" ],
                     choices.values_at("refunded-30", "refunded-60")
        decide("refunded-30")
        assert_equal 2000, refund.amount_cents
      end
    end

    test "the distance charge goes back only with the whole lesson" do
      with_payments do
        teach(surcharge_cents: 1000, surcharge_km: 5)
        disagree
        assert_equal [ "Give back 1 h (all of it): S$90 to Sarah's card", "Give back 55 min: S$73.33 to Sarah's card" ],
                     choices.values_at("refunded-60", "refunded-55")
        decide("refunded-60")
        assert_equal 9000, refund.amount_cents
      end
    end

    # M231.
    def use_what_came_back(minutes)
      Waivers::Set.new(daniel, lesson, minutes: minutes, now: Time.current).call
      create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-22 10:00"), ends_at: t("2026-12-22 10:00") + minutes.minutes)
      assert_equal 0, credit_left
    end

    test "the whole hour is back as credit and used: only the distance charge can still go back, once" do
      with_payments do
        before = wallet_cents
        teach(surcharge_cents: 1000, surcharge_km: 5)
        paid = wallet_cents - before
        use_what_came_back(60)
        disagree
        assert_equal({ "unchanged" => "Leave it as it is", "refunded-60" => "Give back the distance charge: S$10 to Sarah's card" }, choices)
        assert_no_difference("CreditBatch.sum(:minutes)") { decide("refunded-60") }
        assert_equal [ 1000, before + paid - 1000 ], [ refund.amount_cents, wallet_cents ]
        assert_equal "HiCoach looked into it. S$10 goes back to your card. The bank can take some days to show it.", line("student")
        assert_equal "HiCoach looked into it. S$10 goes back to Sarah's card and comes off your wallet.", line("coach")
        assert_match(/decided already/, refused { decide("refunded-60") })
        assert_equal 1000, refund.amount_cents
      end
    end

    test "the hour is back and used, and there was no distance charge: nothing can go back" do
      with_payments do
        teach
        use_what_came_back(60)
        disagree
        assert_equal [ "unchanged" ], choices.keys
        assert_equal "There is nothing left to give back for this lesson.", GiveBack.new(lesson.reload, now: Time.current).problem
      end
    end

    test "the distance charge alone: with a promo code it is the whole S$10, and it isn't offered once the bank has the money" do
      with_payments do
        code = PromoCode.create!(code: "HALF50", coach_profile: daniel, percent_off: 50)
        teach(surcharge_cents: 1000, surcharge_km: 5, promo_code: code)
        assert_equal 5000, lesson.card_payments.sole.charged_cents
        use_what_came_back(60)
        disagree
        assert_equal "Give back the distance charge: S$10 to Sarah's card", choices["refunded-60"]
        CardDispute.create!(card_payment: lesson.card_payments.sole, airwallex_id: "dst_1", stage: "CHARGEBACK", status: "REQUIRES_RESPONSE",
                            amount_cents: 5000, opened_at: Time.current)
        assert_equal [ "unchanged" ], choices.keys
      end
    end

    test "what a code's small payment was raised to isn't a distance charge" do
      with_payments do
        code = PromoCode.create!(code: "MOST", coach_profile: daniel, amount_off_cents: 7950)
        teach(promo_code: code)
        assert_operator lesson.card_payments.sole.charged_cents, :>, 50
        use_what_came_back(60)
        disagree
        assert_equal [ "unchanged" ], choices.keys
      end
    end

    test "a lesson paid with credit: new credit for a year, and nothing comes off the wallet" do
      with_payments do
        teach(credit: 60)
        assert_equal 0, credit_left
        disagree
        before = wallet_cents
        assert_equal "Give back 1 h (all of it): 1 h of credit for Sarah", choices["refunded-60"]
        decide("refunded-60")
        batch = CreditBatch.find_by!(lesson: lesson, source: "decision")
        assert_equal [ 60, Date.new(2027, 12, 14) ], [ batch.minutes, batch.expires_on ]
        assert_equal [ 60, before, 0 ], [ credit_left, wallet_cents, CardRefund.count ]
        assert_equal "HiCoach looked into it. 1 credit refunded for booked or new lessons with Daniel.", line("student")
        assert_includes line("coach"), "1 credit refunded to Sarah for booked or new lessons with you. You keep what you were paid for it"

        # Settling the lesson again changes nothing.
        Credits::Settle.new(lesson.reload, now: Time.current).call
        assert_equal 60, credit_left
      end
    end

    test "a lesson paid half with credit: the card's part goes back first" do
      with_payments do
        teach(credit: 30)
        disagree
        assert_equal [ "Give back 30 min: S$40 to Sarah's card",
                       "Give back 1 h (all of it): S$40 to Sarah's card, and 30 min of credit for Sarah" ],
                     choices.values_at("refunded-30", "refunded-60")
        decide("refunded-60")
        assert_equal [ 4000, 30 ], [ refund.amount_cents, credit_left ]
      end
    end

    test "credit Daniel gave back already is taken back" do
      with_payments do
        teach
        Waivers::Set.new(daniel, lesson, minutes: 30, now: Time.current).call
        assert_equal 30, credit_left
        disagree
        decide("refunded-60")
        assert_equal [ 8000, 0 ], [ refund.amount_cents, credit_left ]
        %w[student coach].each { assert_includes line(_1), "HiCoach takes back the 0.5 credits refunded for this lesson earlier." }
        # Daniel can't give it again.
        assert_nil CreditRefund.for(lesson.reload, now: Time.current)
      end
    end

    test "a lesson weather stopped, some of the rest given back by Daniel: Sarah gets the hour back once, not on top of that" do
      with_payments do
        book(credit: 60)
        travel_to t("2026-12-15 10:35")
        Weather::Report.new(daniel, lesson, stopped_at: t("2026-12-15 10:30"), now: Time.current).call
        travel_to t("2026-12-15 11:01")
        CardChargesJob.perform_now
        Waivers::Set.new(daniel, lesson.reload, minutes: 15, now: Time.current).call
        assert_equal 45, credit_left
        disagree
        decide("refunded-60")
        assert_equal 60, credit_left
      end
    end

    # Spec, "Charging and credits", 6 (Joshua, 12 Dec 2026): credit from a decision is reserved at
    # once for a lesson Sarah has booked on her card.
    test "credit that comes back by a decision goes to the lesson Sarah has booked next" do
      with_payments do
        teach(credit: 60)
        booked = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-22 10:00"), ends_at: t("2026-12-22 11:00"))
        assert_equal [ 0, 0 ], [ booked.reload.reserved_credit_minutes, credit_left ]
        disagree
        decide("refunded-60")

        assert_equal 60, CreditBatch.find_by!(lesson: lesson, source: "decision").minutes
        assert_equal [ 60, 0 ], [ booked.reload.reserved_credit_minutes, credit_left ]
        assert_equal 0, Lessons::Payment.new(booked, now: Time.current).card_cents
      end
    end

    test "credit Daniel gave back that Sarah has used comes off the refund instead" do
      with_payments do
        teach
        Waivers::Set.new(daniel, lesson, minutes: 30, now: Time.current).call
        create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-22 10:00"), ends_at: t("2026-12-22 10:30"))
        assert_equal 0, credit_left
        disagree
        assert_equal [ "Give back 1 h (all of it): S$40 to Sarah's card", nil ], choices.values_at("refunded-60", "refunded-30")
        assert_includes GiveBack.new(lesson.reload, now: Time.current).credit_note, "30 min of it is used or booked with"
        decide("refunded-60")
        assert_equal [ 4000, 30 ], [ refund.amount_cents, CreditBatch.find_by!(lesson: lesson, source: "refund").minutes ]
      end
    end

    test "a payment the bank has taken back, or paid outside the app, can't go back to the card" do
      with_payments do
        teach
        disagree
        CardDispute.create!(card_payment: lesson.card_payments.sole, airwallex_id: "dst_1", stage: "CHARGEBACK", status: "REQUIRES_RESPONSE",
                            amount_cents: 8000, opened_at: Time.current)
        assert_equal [ "unchanged" ], choices.keys
        assert_match(/disputed this payment/, refused { decide("refunded-60") })
        assert_not @disagreement.reload.decided?
      end
    end

    test "a dispute Sarah won keeps the money at her bank, so nothing goes back twice; one Daniel won doesn't stop it" do
      with_payments do
        teach
        disagree
        dispute = CardDispute.create!(card_payment: lesson.card_payments.sole, airwallex_id: "dst_1", stage: "CHARGEBACK", status: "LOST",
                                      amount_cents: 8000, opened_at: Time.current)
        assert_equal [ "unchanged" ], choices.keys
        assert_match(/disputed this payment/, refused { decide("refunded-60") })
        dispute.update!(status: "WON")
        assert_equal "Give back 1 h (all of it): S$80 to Sarah's card", choices["refunded-60"]
      end
    end

    # Spec, "Money taken early": the lesson was called off, its money became credit, and it was booked and paid for again.
    test "credit from money taken early for the lesson isn't credit given back for it" do
      with_payments do
        teach
        CreditBatch.create!(payer: sarah, coach_profile: daniel, sport: sports(:tennis), source: "taken_early", minutes: 60, lesson: lesson,
                            added_at: t("2026-12-14 10:00"), expires_on: Date.new(2027, 12, 13))
        disagree
        assert_nil GiveBack.new(lesson.reload, now: Time.current).credit_note
        decide("refunded-60")
        assert_equal [ 8000, 60 ], [ refund.amount_cents, credit_left ]
      end
    end

    # Sarah's card said no at the lesson's end: she owes S$80.
    def teach_unpaid(fake)
      book
      fake.decline_with = "issuer_declined"
      travel_to t("2026-12-15 11:01")
      CardChargesJob.perform_now
      fake.decline_with = nil
      lesson.reload.unpaid_charge
    end

    test "a lesson still unpaid isn't owed any more, and Sarah can book again" do
      with_payments do |fake|
        owed = teach_unpaid(fake)
        disagree
        assert_equal [ "unchanged", "refunded-60" ], choices.keys
        assert_equal "Give back 1 h (all of it): Sarah no longer owes S$80", choices["refunded-60"]
        before = wallet_cents
        decide("refunded-60")
        assert_equal [ "nobody", staff ], owed.reload.then { [ _1.paid_to, _1.marked_paid_by ] }
        assert_not UnpaidCharge.owing_by?(sarah)
        assert_equal [ before, 0 ], [ wallet_cents, CardRefund.count ]
        assert_equal "HiCoach looked into it. You don't owe anything for this lesson any more.", line("student")
        # Not that the lesson pays him nothing: HiCoach's part of a promo code, or credit, may have paid him.
        assert_equal "HiCoach looked into it. Sarah no longer owes S$80 for this lesson, so you aren't paid that.", line("coach")
        assert_equal [ "Nothing charged to Sarah's card", nil ], coach_payment
        CardChargesJob.perform_now
        assert_empty fake.captured
      end
    end

    test "an unpaid lesson HiCoach had paid Daniel for: that comes off the wallet again" do
      with_payments do |fake|
        before = wallet_cents
        owed = teach_unpaid(fake)
        note = -> { GiveBack.new(lesson.reload, now: Time.current).cover_note }
        assert_nil note.call
        Payments::Unpaid.cover(owed, by: staff, now: Time.current)
        disagree
        assert_equal "HiCoach paid Daniel S$76.12 for this lesson, because Sarah hadn't paid. If Sarah no longer owes it, that comes off Daniel's wallet again.", note.call
        decide("refunded-60")
        assert_equal [ before, nil ], [ wallet_cents, note.call ]
        assert_includes line("coach"), "The S$76.12 HiCoach paid you comes off your wallet."
        # Sarah never paid, so no student gets anything back.
        off = daniel.coach_earnings.where(lesson: lesson)
        assert_equal "HiCoach's decision on a lesson", Coach::Wallet.taken_for(off)
        CoachEarning.create!(coach_profile: daniel, source: "chargeback", amount_cents: -4000, earned_at: Time.current)
        assert_equal "a payment a student gets back and HiCoach's decision on a lesson", Coach::Wallet.taken_for(daniel.coach_earnings)
      end
    end

    # M232: rain stopped it after 30 minutes, the card said no, and Sarah has used the 30 minutes of rain credit.
    def rained_off_unpaid(fake, used: 30, **attributes)
      book(**attributes)
      travel_to t("2026-12-15 10:35")
      Weather::Report.new(daniel, lesson, stopped_at: t("2026-12-15 10:30"), now: Time.current).call
      if used.positive?
        create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-22 10:00"), ends_at: t("2026-12-22 10:00") + used.minutes)
      end
      fake.decline_with = "issuer_declined"
      travel_to t("2026-12-15 11:01")
      CardChargesJob.perform_now
      fake.decline_with = nil
      disagree
      lesson.reload.unpaid_charge
    end

    test "an unpaid lesson with its rain credit used: S$40 is let go, S$40 stays owed, and the card pays that once" do
      with_payments do |fake|
        before = wallet_cents
        owed = rained_off_unpaid(fake)
        assert_equal [ 8000, 0 ], [ owed.amount_cents, credit_left ]
        assert_equal "Give back 1 h (all of it): Sarah no longer owes S$40 and still owes S$40", choices["refunded-60"]
        assert_nil choices["refunded-30"]
        decide("refunded-60")
        assert_match(/decided already/, refused { decide("refunded-60") })

        assert_equal [ 4000, nil ], owed.reload.then { [ _1.amount_cents, _1.paid_at ] }
        assert UnpaidCharge.owing_by?(sarah)
        assert_equal [ before, 0 ], [ wallet_cents, credit_left ]
        assert_equal "HiCoach looked into it. You no longer owe S$40 of this lesson. S$40 is still to pay.", line("student")
        assert_equal "HiCoach looked into it. Sarah no longer owes S$40 of this lesson. S$40 is still to pay.", line("coach")

        owed_line = Admin::LessonMoney.new(Lesson.find(lesson.id)).lines.find { _1.label == "Owed" }
        assert_match(/\AS\$40 \(.+\), after S\$40 was let go when HiCoach decided a disagreement\z/, owed_line.value)

        2.times { Payments::Unpaid.pay(sarah, now: Time.current) }
        assert_equal [ 4000 ], fake.captured.map { _1.is_a?(Hash) ? _1[:amount_cents] : Array(_1).last }
        assert_equal 4000, lesson.card_payments.find_by!(status: "charged").charged_cents
        assert_not UnpaidCharge.owing_by?(sarah)
        assert_equal before + lesson.fee.coach_receives_cents(4000), wallet_cents
        assert_equal "HiCoach looked into it. You no longer owe S$40 of this lesson.", line("student")
      end
    end

    # The lesson booked with the credit is cancelled after the decision, a day before its window or inside it.
    def cancel_what_it_booked(at)
      travel_to t(at)
      booked = Lesson.find_by!(payer: sarah, starts_at: t("2026-12-22 10:00"))
      Lessons::CancelByStudent.new(sarah, booked, scope: "this_lesson", now: Time.current).call
    end

    { "in time, so the credit is theirs again, once" => [ "2026-12-20 10:00", 30 ], "too late, so it is used up" => [ "2026-12-22 08:00", 0 ] }.each do |how, (at, free)|
      test "after the decision the lesson booked with the used credit is cancelled #{how}: what stays owed is still owed" do
        with_payments do |fake|
          owed = rained_off_unpaid(fake)
          decide("refunded-60")
          cancel_what_it_booked(at)
          assert_equal [ free, 4000, nil ], [ credit_left, *owed.reload.then { [ _1.amount_cents, _1.paid_at ] } ]

          Payments::Unpaid.pay(sarah, now: Time.current)
          assert_equal [ free, 4000 ], [ credit_left, lesson.reload.card_payments.find_by!(status: "charged").charged_cents ]
          assert_not UnpaidCharge.owing_by?(sarah)
        end
      end
    end

    test "after the distance charge went back, the used hour comes free again as credit and no more money goes back" do
      with_payments do
        teach(surcharge_cents: 1000, surcharge_km: 5)
        use_what_came_back(60)
        disagree
        decide("refunded-60")
        cancel_what_it_booked("2026-12-20 10:00")
        assert_equal [ 60, 1000 ], [ credit_left, refund.amount_cents ]
      end
    end

    test "with part of the rain credit used, the rest of it is taken back and only the used part stays owed" do
      with_payments do |fake|
        owed = rained_off_unpaid(fake, used: 15)
        # The lesson isn't paid, so what they hadn't used of it is taken back already (Credits::AfterPayment).
        assert_equal 0, credit_left
        decide("refunded-60")
        assert_equal [ 2000, 6000, 0 ], [ owed.reload.amount_cents, lesson.reload.let_go_cents, credit_left ]
      end
    end

    test "with a promo code and a distance charge: the used half after the code stays owed, the distance charge goes" do
      with_payments do |fake|
        code = PromoCode.create!(code: "HALF50", coach_profile: daniel, percent_off: 50)
        owed = rained_off_unpaid(fake, promo_code: code, surcharge_cents: 1000, surcharge_km: 5)
        assert_equal 5000, owed.amount_cents
        decide("refunded-60")
        assert_equal [ 2000, 3000 ], [ owed.reload.amount_cents, lesson.reload.let_go_cents ]
        assert_equal 2000, Lessons::Payment.new(lesson, now: Time.current).card_cents
      end
    end

    test "HiCoach had paid Daniel for it: only his part of the S$40 comes off, and his year counts S$40" do
      with_payments do |fake|
        before = wallet_cents
        owed = rained_off_unpaid(fake)
        Payments::Unpaid.cover(owed, by: staff, now: Time.current)
        decide("refunded-60")
        half = lesson.fee.coach_receives_cents(4000)
        assert_equal before + half, wallet_cents
        assert_includes line("coach"), "#{Copy.money(lesson.fee.coach_receives_cents(8000) - half)} of what HiCoach paid you comes off your wallet."
        assert_no_match(/The other/, line("coach"))
        paid = -> { CoachEarning.where(lesson: lesson).sum { Coach::IncomeStatement.new(daniel, now: t("2027-01-31 10:00"), year: 2026).send(:paid_for, _1) } }
        assert_equal 4000, paid.call
        # Sarah pays the rest: it is HiCoach's, and Daniel isn't paid twice.
        Payments::Unpaid.pay(sarah, now: Time.current)
        assert_equal [ before + half, 4000 ], [ wallet_cents, paid.call ]
      end
    end

    test "HiCoach pays Daniel only after the S$40 was let go: his year counts S$40, before and after Sarah pays" do
      with_payments do |fake|
        owed = rained_off_unpaid(fake)
        decide("refunded-60")
        Payments::Unpaid.cover(owed.reload, by: staff, now: Time.current)
        year = -> { CoachEarning.where(lesson: lesson).map { |it| [ Coach::IncomeStatement.new(daniel, now: t("2027-01-31 10:00"), year: 2026).send(:paid_for, it), it.amount_cents ] } }
        assert_equal [ [ 4000, 3756 ] ], year.call
        Payments::Unpaid.pay(sarah, now: Time.current)
        assert_equal [ [ 4000, 3756 ] ], year.call
      end
    end

    # HiCoach paid Daniel S$76.12 in December. In January S$40 is let go, S$38.56 of it off Daniel, and Sarah pays the rest.
    test "HiCoach had paid Daniel for it in December, and S$40 is let go in January: his statement for December stays as it was" do
      with_payments do |fake|
        owed = rained_off_unpaid(fake)
        Payments::Unpaid.cover(owed, by: staff, now: Time.current)
        paid = lambda do
          [ 2026, 2027 ].map do |year|
            mine = Coach::IncomeStatement.new(CoachProfile.find(daniel.id), year: year, now: t("2027-02-01 10:00"))
            mine.send(:by_month).values.flatten.select { _1.lesson_id == lesson.id }.sum { mine.send(:paid_for, _1) }
          end
        end
        assert_equal [ 8000, 0 ], paid.call

        decide("refunded-60", at: "2027-01-04 15:00")
        travel_to(t("2027-01-05 10:00")) { Payments::Unpaid.pay(sarah, now: Time.current) }
        assert_equal [ 8000, -4000 ], paid.call
      end
    end

    test "Sarah's card is paying the S$80 while staff decide: refused, and nothing is let go" do
      with_payments do |fake|
        owed = rained_off_unpaid(fake)
        payment = lesson.card_payments.order(:created_at).last
        CardPayment.where(id: payment.id).update_all(status: "held", held_at: Time.current)
        assert_raises(Admin::Refused) { decide("refunded-60") }
        assert_equal [ 8000, 0, false ], [ owed.reload.amount_cents, lesson.reload.let_go_cents, @disagreement.reload.decided? ]
      end
    end

    test "a renewed package's credit leaves the S$40 to the card" do
      with_payments do |fake|
        owed = rained_off_unpaid(fake)
        decide("refunded-60")
        batch = give_credit(sarah, 60)
        purchase = Struct.new(:credit_batch, :payer_id, :coach_profile_id, :sport_id).new(batch, sarah.id, daniel.id, lesson.sport_id)
        assert_empty Packages::PayOwed.call(purchase, now: Time.current)
        assert_equal 4000, owed.reload.amount_cents
      end
    end

    # Sarah reports that Daniel didn't show up, and he doesn't answer by midnight.
    def miss(credit: 0)
      book(credit: credit)
      Payments::PlaceHold.new(lesson, now: Time.current).call if credit < 60
      travel_to t("2026-12-15 10:12")
      NoShows::Report.new(sarah, lesson, now: Time.current).call
      travel_to t("2026-12-16 00:00")
      NoShows::AcceptUnanswered.new(now: Time.current).call
      CardHoldsJob.perform_now
      assert_equal "released", lesson.card_payments.sole.status if credit < 60
      disagree(side: "coach", at: "2026-12-16 08:00")
    end

    test "a lesson with a distance charge is charged after all with it, as the choice says" do
      with_payments do |fake|
        miss
        lesson.update!(surcharge_cents: 1000, surcharge_km: 5)
        assert_equal "Charge it after all: S$90, from Sarah's credit first, then the card", choices["charged"]
        decide("charged", at: "2026-12-16 10:00")
        CardChargesJob.perform_now
        assert_equal [ 9000 ], fake.captured.map(&:last)
      end
    end

    # S$80 is asked for at 11:00 and the answer never comes. Sarah's report, sent at 10:59:59, is saved just after, and
    # Daniel doesn't answer by midnight. taken: whether Airwallex took the money.
    # shorter: S$160 is held for 2 h, and the lesson is 1 h by its end; the block runs before that.
    def miss_after_a_lost_answer(fake, taken: true, shorter: false)
      book
      ends_at = lesson.ends_at
      lesson.update!(ends_at: ends_at + 1.hour) if shorter
      hold = Payments::PlaceHold.new(lesson, now: Time.current).call
      lesson.update!(ends_at: ends_at) if shorter
      yield hold if block_given?
      travel_to t("2026-12-15 11:00")
      taken ? fake.lose_answer = true : fake.down = true
      CardChargesJob.perform_now
      fake.lose_answer = fake.down = false
      assert_equal [ "held", 8000 ], hold.reload.values_at(:status, :charged_cents)
      NoShows::Report.new(sarah, lesson.reload, now: t("2026-12-15 10:59:59")).call
      2.times { |n| run_jobs(Time.current + (5 * n).minutes) }
      travel_to t("2026-12-16 00:00")
      NoShows::AcceptUnanswered.new(now: Time.current).call
      hold
    end

    def run_jobs(at)
      travel_to at
      [ CardHoldsJob, CardChargesJob ].each(&:perform_now)
    end

    def students_page = Student::LessonPage.new(Lesson.find(lesson.id), sarah, now: Time.current)
    def students_words = [ students_page.no_show_money, students_page.payment_line ]
    # How staff read the payment, on the lesson's page and on Sarah's.
    def money_labels = [ Admin::LessonMoney.new(Lesson.find(lesson.id)).lines.first.label, Admin::StudentPayments.new(sarah).rows.first.what ]
    def lessons_earning = CoachEarning.where(lesson: lesson).sum(:amount_cents)

    def class_runs(at)
      travel_to t(at)
      [ ClassPaymentsJob, CardRefundsJob ].each(&:perform_now)
    end

    # The holds check has asked Airwallex, so HiCoach knows of the S$80; it hasn't gone back yet.
    def miss_and_find_out(fake, **, &)
      miss_after_a_lost_answer(fake, **, &).tap { 2.times { |n| run_jobs(t("2026-12-16 00:05") + (5 * n).minutes) } }
    end

    def refund_turned_down(fake)
      fake.refund_becomes(CardRefund.sole.airwallex_id, "FAILED", failure_reason: "closed")
    end

    # What the card paid in all, less what is back on it.
    def card_is_down(fake) = fake.captured.sum(&:last) - fake.refunds.values.reject { _1[:state] == "FAILED" }.sum { _1[:amount_cents] }

    test "money taken for a lesson whose answer was lost, and then nobody answers the no-show report: it goes back to the card, once" do
      with_payments do |fake|
        hold = miss_after_a_lost_answer(fake)
        checking = "HiCoach is still checking the payment."
        # From the first minute, before the holds check has asked Airwallex.
        assert_equal [ checking, checking.delete_suffix(".") ], students_words
        assert_equal checking.delete_suffix("."), coach_payment.first

        2.times { |n| run_jobs(t("2026-12-16 00:05") + (5 * n).minutes) }
        left = LeftOverPayment.sole
        assert_equal [ hold, 8000, LeftOverPayment::ASKED_FOR, nil ], [ left.card_payment, left.amount_cents, left.why, left.settled_at ]
        back = "The S$80 already taken from your card goes back to it."
        assert_equal [ back, back.delete_suffix(".") ], students_words

        2.times { class_runs("2026-12-16 00:15") }
        assert_equal [ [ 8000 ], "returned", 0 ], [ fake.refunds.values.map { _1[:amount_cents] }, hold.reload.status, card_is_down(fake) ]
        assert_equal [ 0, 0, false ], [ credit_left, lessons_earning, UnpaidCharge.exists? ]
        assert_equal back, students_words.first
        assert_equal "S$80 charged to your card, S$80 is going back", students_words.last
        assert_equal "Nothing charged to Sarah's card", coach_payment.first

        fake.refund_becomes(CardRefund.sole.airwallex_id, "SETTLED")
        class_runs("2026-12-16 00:30")
        assert_equal [ "The S$80 already taken from your card went back to it.", "S$80 charged to your card, S$80 went back" ], students_words
      end
    end

    test "staff settled it by hand before it went back: it isn't sent on top of that" do
      with_payments do |fake|
        miss_and_find_out(fake)
        LeftOverPayment.sole.settle(by: staff)
        class_runs("2026-12-16 00:15")
        assert_equal 0, CardRefund.count
      end
    end

    test "it isn't sent back while her bank deals with it, and is once HiCoach has won" do
      with_payments do |fake|
        hold = miss_and_find_out(fake)
        fake.dispute_becomes("dst_1", intent_id: hold.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 8000, respond_by: 5.days.from_now)
        Payments::Chargeback.new("dst_1", now: Time.current).call
        class_runs("2026-12-16 00:15")
        assert_equal [ 0, "released" ], [ CardRefund.count, hold.reload.status ]
        assert_match(/bank is dealing with the S\$80 already taken/, ChargeAfterAll.new(Lesson.find(lesson.id), now: Time.current).note)

        fake.dispute_becomes("dst_1", intent_id: hold.intent_id, stage: "CHARGEBACK", status: "WON", amount_cents: 8000)
        Payments::Chargeback.new("dst_1", now: Time.current).call
        class_runs("2026-12-16 00:20")
        assert_equal [ [ 8000 ], "returned" ], [ fake.refunds.values.map { _1[:amount_cents] }, hold.reload.status ]
      end
    end

    test "her bank took the S$80 back for good: staff read to mark it settled first, and then the card can be charged" do
      with_payments do |fake|
        hold = miss_and_find_out(fake)
        fake.dispute_becomes("dst_1", intent_id: hold.intent_id, stage: "CHARGEBACK", status: "LOST", amount_cents: 8000)
        Payments::Chargeback.new("dst_1", now: Time.current).call
        note = -> { ChargeAfterAll.new(Lesson.find(lesson.id), now: Time.current).note }
        assert_match(/bank has decided about the S\$80 .+ Mark it settled there first\.\z/, note.call)
        LeftOverPayment.sole.settle(by: staff)
        assert_nil note.call
      end
    end

    # Who took it => what goes back.
    { "Airwallex took all S$160 before HiCoach asked" => 16_000, "HiCoach's own try took S$80" => 8000 }.each do |what, cents|
      test "the lesson was made shorter after S$160 was held, and #{what}: #{Copy.money(cents)} goes back" do
        with_payments do |fake|
          hold = miss_after_a_lost_answer(fake, taken: cents == 8000, shorter: true) do
            assert_equal 16_000, _1.amount_cents
            fake.intent_becomes(_1.intent_id, "SUCCEEDED") if cents == 16_000
          end
          2.times { |n| run_jobs(t("2026-12-16 00:05") + (5 * n).minutes) }
          assert_equal [ hold.id, cents, LeftOverPayment::ASKED_FOR ], LeftOverPayment.sole.values_at(:card_payment_id, :amount_cents, :why)
          assert_equal [ "released", cents ], [ hold.reload.status, hold.taken_cents ]
          fake.captured << [ hold.intent_id, cents ] if cents == 16_000
          class_runs("2026-12-16 00:15")
          assert_equal [ [ cents ], 0, 0 ], [ fake.refunds.values.map { _1[:amount_cents] }, credit_left, lessons_earning ]
        end
      end
    end

    test "the family's notice doesn't say that nothing is charged while the payment is checked" do
      with_payments do |fake|
        miss_after_a_lost_answer(fake)
        said = Push::Words.new(Notification.where(user: sarah, kind: "no_show_accepted").sole).message.body
        assert_match(/was cancelled because Daniel didn't show up\. HiCoach is still checking the payment\.\z/, said)
      end
    end

    test "the money was never taken: the hold is let go and nothing is charged" do
      with_payments do |fake|
        hold = miss_after_a_lost_answer(fake, taken: false)
        run_jobs(t("2026-12-16 00:05"))
        assert_equal [ "released", 0, [] ], [ hold.reload.status, LeftOverPayment.count, fake.captured ]
        assert_equal [ "Nothing is charged.", "Nothing charged" ], students_words
      end
    end

    test "before HiCoach knows whether the S$80 was taken, the lesson can't be charged after all" do
      with_payments do |fake|
        miss_after_a_lost_answer(fake)
        disagree(side: "coach", at: "2026-12-16 08:00")
        said = "HiCoach asked the card for S$80 for this lesson and the answer was lost, so it can't be charged after all yet: the card could pay twice. " \
               "HiCoach asks again within minutes. Try again then."
        assert_equal said, ChargeAfterAll.new(Lesson.find(lesson.id), now: Time.current).note
        assert_not choices.key?("charged")
        assert_equal(said, refused { decide("charged", at: "2026-12-16 09:00") })
      end
    end

    test "Daniel was there, and the S$80 is still at HiCoach: it pays for the lesson, and nothing is charged again or goes back" do
      with_payments do |fake|
        hold = miss_and_find_out(fake)
        disagree(side: "coach", at: "2026-12-16 00:11")
        assert_equal "Charge it after all: S$80, from the S$80 already taken from Sarah's card", choices["charged"]
        assert_equal "This lesson costs nothing as it stands, so there is nothing to give back here. What becomes of the S$80 already taken from Sarah's card " \
                     "is on the lesson's own page.", GiveBack.new(Lesson.find(lesson.id), now: Time.current).problem
        decide("charged", at: "2026-12-16 00:12")
        # It was taken at the lesson's end, not before it.
        assert_equal [ "Taken from the card", "Taken" ], money_labels
        2.times { |n| run_jobs(t("2026-12-16 00:15") + n.minutes) }
        assert_equal [ "Charged to the card", "Taken" ], money_labels
        assert_not_includes Student::PaymentHistory.new(sarah).months.sum([], &:rows).map(&:to_s).join, "taken before"
        class_runs("2026-12-16 00:20")
        assert_equal [ "completed", "charged", 8000, 7612 ], [ lesson.reload.status, hold.reload.status, card_is_down(fake), lessons_earning ]
        assert_equal [ 1, 0, 0 ], [ fake.captured.size, CardRefund.count, LeftOverPayment.count ]
        assert_equal "S$80 charged to your card", students_words.last
      end
    end

    # Credit that is free by then is left for her other lessons: the S$80 is already taken.
    { 60 => "an hour", 30 => "half an hour" }.each do |free, what|
      test "Daniel was there and she has #{what} of credit too: the S$80 not yet sent back pays all of it, and she keeps the credit" do
        with_payments do |fake|
          hold = miss_and_find_out(fake)
          batch = give_credit(sarah, free)
          disagree(side: "coach", at: "2026-12-16 00:11")
          assert_equal "Charge it after all: S$80, from the S$80 already taken from Sarah's card", choices["charged"]
          decide("charged", at: "2026-12-16 00:12")
          2.times { |n| run_jobs(t("2026-12-16 00:15") + n.minutes) }
          class_runs("2026-12-16 00:20")
          assert_equal [ "completed", "charged", 8000, 7612 ], [ lesson.reload.status, hold.reload.status, card_is_down(fake), lessons_earning ]
          assert_equal [ free, 0, 0, 0 ], [ batch.reload.left_minutes, UnpaidCharge.count, CardRefund.count, LeftOverPayment.count ]
        end
      end
    end

    test "S$160 was taken for the S$80 lesson and Daniel was there: S$80 pays for it, and the rest is on staff's list" do
      with_payments do |fake|
        hold = miss_and_find_out(fake, taken: false, shorter: true) { fake.intent_becomes(_1.intent_id, "SUCCEEDED") }
        disagree(side: "coach", at: "2026-12-16 00:11")
        assert_equal "Charge it after all: S$80, from the S$160 already taken from Sarah's card", choices["charged"]
        decide("charged", at: "2026-12-16 00:12")
        run_jobs(t("2026-12-16 00:15"))
        left = LeftOverPayment.sole
        assert_equal [ "charged", 7612, [], 8000, LeftOverPayment::ALL_HELD, nil ],
                     [ hold.reload.status, lessons_earning, fake.captured, left.amount_cents, left.why, left.card_refund_id ]
      end
    end

    # What had become of the S$80 by the time staff decide.
    [ "is on its way back", "has gone back" ].each do |what|
      test "Daniel was there, and the S$80 #{what}: the card pays the lesson, so Sarah is down S$80 once" do
        with_payments do |fake|
          hold = miss_and_find_out(fake)
          class_runs("2026-12-16 00:15")
          if what == "has gone back"
            fake.refund_becomes(CardRefund.sole.airwallex_id, "SETTLED")
            class_runs("2026-12-16 00:20")
          end
          disagree(side: "coach", at: "2026-12-16 08:00")
          assert_equal "Charge it after all: S$80, from Sarah's credit first, then the card", choices["charged"]
          decide("charged", at: "2026-12-16 09:00")
          2.times { |n| run_jobs(t("2026-12-16 09:05") + n.minutes) }
          class_runs("2026-12-16 09:10")
          assert_equal [ "completed", "returned", 8000, 7612 ], [ lesson.reload.status, hold.reload.status, card_is_down(fake), lessons_earning ]
          assert_equal [ 8000, 8000 ], fake.captured.map(&:last)
        end
      end
    end

    test "the refund was turned down before staff decide: the S$80 pays for the lesson, and the refund is on nobody's list any more" do
      with_payments do |fake|
        hold = miss_and_find_out(fake)
        class_runs("2026-12-16 00:15")
        refund_turned_down(fake)
        class_runs("2026-12-16 00:20")
        assert_equal 1, CardRefund.waiting_for_staff.count
        disagree(side: "coach", at: "2026-12-16 08:00")
        assert_equal "Charge it after all: S$80, from the S$80 already taken from Sarah's card", choices["charged"]
        decide("charged", at: "2026-12-16 09:00")
        2.times { |n| run_jobs(t("2026-12-16 09:05") + n.minutes) }
        class_runs("2026-12-16 09:10")
        assert_equal [ "completed", "charged", 8000, 7612, 1 ],
                     [ lesson.reload.status, hold.reload.status, card_is_down(fake), lessons_earning, fake.captured.size ]
        assert_equal [ "dropped", 0 ], [ CardRefund.sole.status, CardRefund.waiting_for_staff.count ]
        assert_equal "S$80 charged to your card", students_words.last
        assert_equal "That refund isn't waiting to be sent again.", refused { Payments::SendRefund.again!(CardRefund.sole, by: staff) }
      end
    end

    test "the refund is turned down after staff decide, and her card says no: the S$80 pays what she owes" do
      with_payments do |fake|
        hold = miss_and_find_out(fake)
        class_runs("2026-12-16 00:15")
        disagree(side: "coach", at: "2026-12-16 08:00")
        decide("charged", at: "2026-12-16 09:00")
        fake.decline_with = "insufficient_funds"
        2.times { |n| run_jobs(t("2026-12-16 09:05") + n.minutes) }
        assert_equal 8000, UnpaidCharge.find_by!(lesson: lesson).amount_cents
        refund_turned_down(fake)
        class_runs("2026-12-16 09:10")
        2.times { |n| class_runs("2026-12-16 09:1#{5 + n}") }
        run_jobs(t("2026-12-16 09:20"))
        assert UnpaidCharge.find_by!(lesson: lesson).paid?
        assert_equal [ "charged", 8000, 7612, 1 ], [ hold.reload.status, card_is_down(fake), lessons_earning, fake.captured.size ]
      end
    end

    test "the refund is turned down once the card has paid the lesson: it waits for staff to send it again" do
      with_payments do |fake|
        hold = miss_and_find_out(fake)
        class_runs("2026-12-16 00:15")
        disagree(side: "coach", at: "2026-12-16 08:00")
        decide("charged", at: "2026-12-16 09:00")
        run_jobs(t("2026-12-16 09:05"))
        refund_turned_down(fake)
        2.times { |n| class_runs("2026-12-16 09:1#{n}") }
        assert_equal [ "returned", 1, 7612 ], [ hold.reload.status, CardRefund.waiting_for_staff.count, lessons_earning ]
        Payments::SendRefund.again!(CardRefund.sole, by: staff)
        class_runs("2026-12-16 09:20")
        assert_equal 8000, card_is_down(fake)
      end
    end

    test "somebody gave the S$80 back in Airwallex's web app: it doesn't pay for the lesson, and the card does" do
      with_payments do |fake|
        hold = miss_and_find_out(fake)
        fake.refund_in_web_app(hold.intent_id, 8000)
        disagree(side: "coach", at: "2026-12-16 00:11")
        decide("charged", at: "2026-12-16 00:12")
        2.times { |n| run_jobs(t("2026-12-16 00:15") + n.minutes) }
        assert_equal [ 8000, 7612 ], [ card_is_down(fake), lessons_earning ]
      end
    end

    test "a free lesson can't be charged after all" do
      with_payments do
        miss
        lesson.update!(rate_cents: 0)
        assert_equal [ "unchanged" ], choices.keys
      end
    end

    # The same, the lesson being paid with credit.
    def miss_with_credit
      travel_to t("2026-12-13 10:00")
      book
      assert_equal 60, lesson.reload.reserved_credit_minutes
      travel_to t("2026-12-15 10:12")
      NoShows::Report.new(sarah, lesson, now: Time.current).call
      travel_to t("2026-12-16 00:00")
      NoShows::AcceptUnanswered.new(now: Time.current).call
      disagree(side: "coach", at: "2026-12-16 08:00")
    end

    test "the charge-after-all choice names the price after the lesson's promo code" do
      with_payments do
        miss
        lesson.update!(promo_code: PromoCode.create!(code: "SUMMER10", coach_profile: lesson.coach_profile, percent_off: 50))
        assert_equal "Charge it after all: S$40, from Sarah's credit first, then the card", choices["charged"]
      end
    end

    test "a code takes nothing off what credit pays, so the choice names the credit's worth, and that is what is used" do
      with_payments do |fake|
        miss
        lesson.update!(promo_code: PromoCode.create!(code: "SUMMER10", coach_profile: lesson.coach_profile, percent_off: 50))
        give_credit(sarah, 60)
        assert_equal "Charge it after all: S$80, from Sarah's credit first, then the card", choices["charged"]
        decide("charged", at: "2026-12-16 10:00")
        CardChargesJob.perform_now
        assert_equal [ 60, [] ], [ lesson.reload.reserved_credit_minutes, fake.captured ]
      end
    end

    test "charged after all, a lesson booked in time with credit past its last day since uses that credit, not the card" do
      with_payments do |fake|
        give_credit(sarah, 60, expires_on: Date.new(2026, 12, 14))
        miss_with_credit
        assert_equal "Charge it after all: S$80, from Sarah's credit first, then the card", choices["charged"]
        decide("charged", at: "2026-12-16 10:00")
        CardChargesJob.perform_now
        assert_equal [ 60, [ "used" ], [] ], [ lesson.reload.reserved_credit_minutes, lesson.credit_uses.map(&:status), fake.captured ]
      end
    end

    test "charged after all, when another lesson took half of that credit before its last day: the other half pays, and the card the rest" do
      with_payments do |fake|
        batch = give_credit(sarah, 60, expires_on: Date.new(2026, 12, 16))
        miss_with_credit
        other = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-20 13:00"), ends_at: t("2026-12-20 13:30")).reload
        assert_equal [ 30, 30 ], [ other.reserved_credit_minutes, batch.reload.left_minutes ]
        assert_equal "Charge it after all: S$80, from Sarah's credit first, then the card", choices["charged"]
        travel_to t("2026-12-17 10:00")
        sarah.update!(switched_off_at: Time.current)
        assert_equal 4000, Disagreements::ChargeAfterAll.new(Lesson.find(lesson.id), now: Time.current).not_charged_cents
        sarah.update!(switched_off_at: nil)
        decide("charged", at: "2026-12-17 10:00")
        CardChargesJob.perform_now
        assert_equal [ 30, [ "used" ], [ 4000 ] ], [ lesson.reload.reserved_credit_minutes, lesson.credit_uses.map(&:status), fake.captured.map(&:last) ]
      end
    end

    test "with a code for the whole price there is nothing to pay, and everyone reads that" do
      with_payments do |fake|
        miss
        lesson.update!(promo_code: PromoCode.create!(code: "SUMMER10", coach_profile: lesson.coach_profile, percent_off: 100))
        assert_equal "Charge it after all: nothing to pay, SUMMER10 takes off the whole price", choices["charged"]
        decide("charged", at: "2026-12-16 10:00")
        said = "HiCoach looked into it and decided the lesson went ahead. There is nothing to pay for it."
        assert_equal [ said, said ], [ line("student"), line("coach") ]
        CardChargesJob.perform_now
        assert_equal [ "completed", [], said ], [ lesson.reload.status, fake.captured, line("coach") ]
      end
    end

    test "for Daniel: a lesson cancelled as a no-show is charged after all" do
      with_payments do |fake|
        before = wallet_cents
        miss
        assert_equal [ "unchanged", "charged" ], choices.keys
        assert_equal "Charge it after all: S$80, from Sarah's credit first, then the card", choices["charged"]
        decide("charged", at: "2026-12-16 10:00")
        assert_nil lesson.reload.cancellation
        step = Admin::LessonTimeline.new(lesson).rows.last
        assert_equal [ "Back on (HiCoach decided to charge it after all)", staff.name ], [ step.what, step.who ], "no holiday brought it back"
        assert_includes line("coach"), "You're paid once Sarah's payment goes through."
        CardChargesJob.perform_now
        assert_equal [ "completed", [ 8000 ], before + 7612 ], [ lesson.reload.status, fake.captured.map(&:last), wallet_cents ]
        assert_equal "HiCoach looked into it and decided the lesson went ahead, so it is charged in full.", line("student")
        assert_equal line("student"), line("coach"), "paid: Daniel waits for nothing"
      end
    end

    test "for Daniel, and Sarah's card says no or is gone: it is an unpaid lesson like any other" do
      with_payments do |fake|
        miss
        fake.decline_with = "issuer_declined"
        decide("charged", at: "2026-12-16 10:00")
        CardChargesJob.perform_now
        assert_equal [ "completed", 8000 ], [ lesson.reload.status, lesson.unpaid_charge.amount_cents ]
        assert_includes line("coach"), "You're paid once Sarah's payment goes through."
      end
    end

    test "for Daniel, with no card left to try, Sarah still owes it" do
      with_payments do
        miss
        PaymentCard.where(user: sarah).update_all(status: "replaced")
        decide("charged", at: "2026-12-16 10:00")
        CardChargesJob.perform_now
        assert_equal 8000, lesson.reload.unpaid_charge.amount_cents
      end
    end

    # Sarah's account is shut after Daniel disagreed, before staff decide.
    def shut_sarah(by)
      if by == :closed_at then Identity::Access.shut!(sarah, by, now: Time.current)
      else Admin::AccountSwitches.off(sarah, reason: "Asked to be shut out", by: staff, now: Time.current)
      end
    end

    def charge_after_all = ChargeAfterAll.new(Lesson.find(lesson.id), now: Time.current)

    test "for Daniel, while Sarah's account is off: staff read first that S$80 waits, and it is charged once it is on again" do
      with_payments do |fake|
        before = wallet_cents
        miss
        assert_nil charge_after_all.note
        shut_sarah(:switched_off_at)
        assert_equal "Charge it after all: S$80, from Sarah's credit first, then the card once the account is on again", choices["charged"]
        assert_equal "Sarah's account is switched off, so S$80 can't be charged now. If you charge it after all, the card is charged once the " \
                     "account is on again, and Daniel is paid then. HiCoach can pay Daniel before that: open Sarah's page, under Account.",
                     charge_after_all.note
        decide("charged", at: "2026-12-16 10:00")
        CardChargesJob.perform_now
        assert_equal [ "confirmed", [], before ], [ lesson.reload.status, fake.captured, wallet_cents ]
        assert_equal "S$80 isn't charged, because Sarah's account is switched off. HiCoach can pay Daniel: open Sarah's page, under Account.",
                     charge_after_all.not_charged_line
        said = "HiCoach looked into it and decided the lesson went ahead. S$80 for it can't be charged right now"
        assert_equal [ "#{said}.", "#{said}, so you aren't paid for it yet." ], %w[student coach].map { line(_1) }

        Admin::AccountSwitches.on(sarah, by: staff, now: Time.current)
        CardChargesJob.perform_now
        assert_equal [ "completed", [ 8000 ], before + 7612 ], [ lesson.reload.status, fake.captured.map(&:last), wallet_cents ]
        assert_equal [ "HiCoach looked into it and decided the lesson went ahead, so it is charged in full." ] * 2, %w[student coach].map { line(_1) }
      end
    end

    test "for Daniel, when HiCoach paid him while Sarah's account was off: once it is on again he isn't paid twice" do
      with_payments do
        before = wallet_cents
        miss
        shut_sarah(:switched_off_at)
        decide("charged", at: "2026-12-16 10:00")
        SwitchedOff.cover(lesson, by: staff, now: Time.current)
        Admin::AccountSwitches.on(sarah, by: staff, now: Time.current)
        2.times { CardChargesJob.perform_now }
        assert_equal [ before + 7612, [ 7612 ] ], [ wallet_cents, CoachEarning.where(lesson: lesson).pluck(:amount_cents) ]
        assert_equal "HiCoach looked into it and decided the lesson went ahead. HiCoach has paid you for it.", line("coach")
      end
    end

    test "for Daniel, when Sarah closed the account: S$80 is never charged, and Daniel reads it once HiCoach has paid" do
      with_payments do |fake|
        before = wallet_cents
        miss
        shut_sarah(:closed_at)
        assert_equal "Charge it after all: S$80, from Sarah's credit first, but the card of a closed account can't be charged", choices["charged"]
        assert_equal "Sarah's account is closed, so S$80 can't be charged, now or later. If you charge it after all, Daniel is only paid " \
                     "if HiCoach pays: open Sarah's page, under Account.", charge_after_all.note
        decide("charged", at: "2026-12-16 10:00")
        CardChargesJob.perform_now
        assert_equal [ "confirmed", before ], [ lesson.reload.status, wallet_cents ]
        assert_match(/so you aren't paid for it yet\.\z/, line("coach"))

        SwitchedOff.cover(lesson, by: staff, now: Time.current)
        assert_equal [ [], before + 7612, 8000 ], [ fake.captured, wallet_cents, lesson.reload.unpaid_charge.amount_cents ]
        assert_equal "HiCoach looked into it and decided the lesson went ahead. HiCoach has paid you for it.", line("coach")
      end
    end

    { 30 => 4000, 60 => nil }.each do |credit, not_charged|
      test "for Daniel, when Sarah closed the account with #{credit} min of credit: the credit pays its part, and only the card's isn't charged" do
        with_payments do |fake|
          miss(credit: credit)
          shut_sarah(:closed_at)
          assert_equal [ not_charged, not_charged.nil? ], [ charge_after_all.not_charged_cents, charge_after_all.note.nil? ]
          decide("charged", at: "2026-12-16 10:00")
          2.times do
            assert_equal [ not_charged ], [ (charge_after_all.not_charged_cents if lesson.reload.status == "confirmed") ]
            CardChargesJob.perform_now
          end
          assert_equal [ [], credit, not_charged ? "confirmed" : "completed" ],
                       [ fake.captured, lesson.reload.reserved_credit_minutes, lesson.status ]
          assert_includes line("coach"), not_charged ? "S$40 for it can't be charged right now, so you aren't paid for it yet." : "so 1 h of credit is used."
        end
      end
    end

    test "credit for Sarah when Daniel's account is off: staff read first that nobody can book with it, and Sarah isn't sent to book" do
      with_payments do
        teach(credit: 60)
        disagree
        note = -> { GiveBack.new(Lesson.find(lesson.id), now: Time.current).no_booking_note }
        assert_nil note.call
        Admin::AccountSwitches.off(daniel.user, reason: "Left", by: staff, now: Time.current)
        assert_equal "Daniel's account is switched off, so Sarah can't book with credit you give back here. " \
                     "It is listed on Daniel's page, under \"Credit that is not paid back\", to settle by hand.", note.call
        decide("refunded-60")
        assert_equal [ 60 ], Packages::PayBack.left_out(daniel, now: Time.current).select { |batch, _| batch.lesson_id == lesson.id }.map(&:last)
        assert_equal "HiCoach looked into it. 1 credit refunded. Daniel isn't taking bookings on HiCoach right now, " \
                     "so write to hello@hicoach.app about it.", line("student")
      end
    end

    { switched_off_at: "switched off, so credit you give back here can't be booked with until the account is on again.",
      closed_at: "closed, so credit you give back here can't be booked with. The Payouts page lists it, to settle by hand." }.each do |by, note|
      test "credit for Sarah when her own account is #{by == :closed_at ? 'closed' : 'off'}: staff read first that it can't be booked with, and Daniel reads of no new lesson" do
        with_payments do
          teach(credit: 60)
          disagree(side: "coach")
          shut_sarah(by)
          assert_equal "Sarah's account is #{note}", GiveBack.new(Lesson.find(lesson.id), now: Time.current).no_booking_note
          before = wallet_cents
          decide("refunded-60")
          assert_equal "HiCoach looked into it. 1 credit refunded to Sarah. You keep what you were paid for it.", line("coach")
          assert_equal before, wallet_cents
          assert_equal "HiCoach looked into it. 1 of Sarah's credits refunded.", Page.new(lesson.reload, side: "student", viewer: users(:lisa), now: Time.current).line
          listed = Student::CloseAccount.for_staff(now: Time.current).select { _1.user == sarah && _1.line.start_with?("Unused: 1 h of credit with Daniel Reyes.") }
          assert_equal by == :closed_at ? 1 : 0, listed.size
          next if by == :closed_at

          Admin::AccountSwitches.on(sarah, by: staff, now: Time.current)
          assert_includes line("coach"), "1 credit refunded to Sarah for booked or new lessons with you."
        end
      end
    end

    test "money for Sarah's card when Daniel's account is off: nothing is said about credit" do
      with_payments do
        teach
        disagree
        Admin::AccountSwitches.off(daniel.user, reason: "Left", by: staff, now: Time.current)
        assert_nil GiveBack.new(Lesson.find(lesson.id), now: Time.current).no_booking_note
      end
    end

    test "a lesson that went ahead can't be charged again, nor one that cost nothing given back" do
      with_payments do
        teach
        disagree
        assert_match(/didn't show up/, refused { decide("charged") })
        assert_match(/how much/, refused { decide("refunded-61") })
        assert_match(/Pick a decision/, refused { decide("") })
        assert_equal [ false, 0 ], [ @disagreement.reload.decided?, CardRefund.count ]
      end
    end

    test "a lesson Daniel cancelled for weather isn't one to charge after all: only a no-show is" do
      with_payments do
        book
        Lessons::CancelByCoach.new(daniel, lesson, reason: "weather", scope: "this_lesson", now: t("2026-12-15 09:00")).call
        lesson.reload
        disagree
        assert_not_includes choices.keys, "charged"
        assert_match(/didn't show up/, refused { decide("charged") })
        assert_equal "weather", lesson.reload.cancellation.reason
      end
    end

    test "a no-show that cost nothing has nothing to give back" do
      with_payments do
        miss
        assert_match(/Nothing was charged/, refused { decide("refunded-60", at: "2026-12-16 10:00") })
      end
    end

    test "a refund Airwallex refuses or fails waits for staff, who send it again" do
      with_payments do |fake|
        teach
        disagree
        decide("refunded-60")
        told = -> { Notification.where(kind: "refund_failed").map { [ _1.user, _1.title, _1.body ] } }
        fake.down = true
        CardRefundsJob.perform_now
        assert_empty told.call, "Airwallex couldn't be reached: it is tried again"
        fake.down = false
        fake.refuse_refund = true
        CardRefundsJob.perform_now
        assert_equal [ "failed", "Airwallex wouldn't make the refund (refused)" ], [ refund.status, refund.failure_reason ]
        once = [ [ sarah, "Refund didn't go through", "Your lesson on Tue 15 Dec, 10:00 am: S$80 couldn't be sent back to your card. HiCoach sorts that out." ] ]
        assert_equal once, told.call

        fake.refuse_refund = false
        Payments::SendRefund.again!(refund, by: staff)
        CardRefundsJob.perform_now
        id = refund.airwallex_id
        fake.refund_becomes(id, "FAILED", failure_reason: "insufficient balance")
        CardRefundsJob.perform_now
        assert_equal [ "failed", "insufficient balance" ], [ refund.status, refund.failure_reason ]
        assert_equal once, told.call, "not told again when it fails again"

        Payments::SendRefund.again!(refund, by: staff)
        CardRefundsJob.perform_now
        assert_equal [ "sent", 2 ], [ refund.status, fake.refunds.size ]
        assert_raises(Admin::Refused) { Payments::SendRefund.again!(refund, by: staff) }
        assert_empty Notification.where(kind: "refund_sent"), "it can still fail, so nobody reads yet that it went back"

        fake.refund_becomes(refund.airwallex_id, "SETTLED")
        2.times { CardRefundsJob.perform_now }
        assert_equal "done", refund.status
        assert_equal [ [ sarah, "Refund sent", "Your lesson on Tue 15 Dec, 10:00 am: S$80 was sent back to your card after all. It can take a few days to show." ] ],
                     Notification.where(kind: "refund_sent").map { [ _1.user, _1.title, _1.body ] }
      end
    end

    test "a refund that went back at once has no notice of its own" do
      with_payments do |fake|
        teach
        disagree
        decide("refunded-60")
        CardRefundsJob.perform_now
        fake.refund_becomes(refund.airwallex_id, "SETTLED")
        CardRefundsJob.perform_now
        assert_equal "done", refund.status
        assert_empty Notification.where(kind: "refund_sent"), "the decision said that it goes back"
      end
    end

    test "the coach hears once that the student's refund failed, and that it costs them nothing more" do
      with_payments do |fake|
        teach
        disagree
        decide("refunded-60")
        wallet = -> { Coach::Wallet.available_cents(daniel, Time.current) }
        before = wallet.call
        fake.refuse_refund = true
        CardRefundsJob.perform_now
        Payments::SendRefund.again!(refund, by: staff)
        CardRefundsJob.perform_now
        notice = Notification.where(kind: "student_refund_failed").sole
        assert_equal [ daniel.user, "Refund didn't go through", "The lesson with Sarah on Tue 15 Dec, 10:00 am: S$80 couldn't be sent back to Sarah's card yet. " \
                                                                "HiCoach sorts that out. Nothing more comes off your wallet for it." ],
                     [ notice.user, notice.title, notice.body ]
        assert_equal before, wallet.call
      end
    end

    test "a coach whose account is switched off meanwhile is told neither that a refund failed nor what HiCoach makes up" do
      with_payments do |fake|
        teach
        disagree
        decide("refunded-60")
        daniel.user.update_columns(switched_off_at: Time.current)
        CardRefundsJob.perform_now
        make_up("40")
        fake.refund_becomes(refund.airwallex_id, "FAILED", failure_reason: "closed")
        CardRefundsJob.perform_now
        assert_equal "failed", refund.status
        assert_equal 4000, CoachEarning.where(source: MakeUp::SOURCE).sum(:amount_cents)
        assert_empty Notification.where(user: daniel.user, kind: %w[student_refund_failed lesson_paid_later])
      end
    end

    test "only staff named to approve payouts can send a refund again" do
      other = User.create!(email: "nina@hicoach.app", name: "Nina Staff", roles: [ "admin" ], password: "correct-horse")
      StaffMember.create!(email: other.email, user: other, approves_payouts: false)
      with_payments do |fake|
        teach
        disagree
        decide("refunded-60")
        fake.refuse_refund = true
        CardRefundsJob.perform_now
        assert_match(/Only staff named to approve payouts/, refused { Payments::SendRefund.again!(refund, by: other) })
        assert_equal "failed", refund.status
      end
    end

    test "a refund that fails for a reason nobody expected is reported to staff, and the next one is sent all the same" do
      with_payments do |fake|
        teach
        disagree
        decide("refunded-60")
        first = refund
        second = first.dup.tap { _1.update!(request_id: SecureRandom.uuid) }
        bad, good = [ first, second ].sort_by(&:id)
        send = Payments::SendRefund.method(:new)
        failing = ->(refund) { refund == bad ? raise(KeyError) : send.call(refund) }

        reports = Payments::SendRefund.stub(:new, failing) { capture_error_reports(KeyError) { CardRefundsJob.perform_now } }
        assert_equal [ "CardRefund #{bad.id}" ], reports.map { _1.context[:refund_not_sent] }
        assert_equal [ %w[starting sent], 1 ], [ [ bad, good ].map { _1.reload.status }, fake.refunds.size ]
      end
    end

    # Somebody gave Sarah part of her S$80 in Airwallex's web app before staff decide.
    def by_hand(fake, cents) = fake.refund_in_web_app(lesson.card_payments.sole.intent_id, cents)
    def decide_seeing(cents, choice, at: "2026-12-15 15:00", paid_by: "hicoach")
      travel_to t(at)
      Decide.new(@disagreement.reload, choice: choice, decision: "The photos show it.", by: staff, now: Time.current, by_hand_cents: cents, by_hand_paid_by: paid_by).call
    end

    def card_got(fake) = fake.refunds.values.reject { _1[:state] == "FAILED" }.sum { _1[:amount_cents] }

    test "S$40 given back in Airwallex's web app before staff decide: they are told, and only the rest is offered and sent" do
      with_payments do |fake|
        before = wallet_cents
        teach
        disagree
        by_hand(fake, 4000)
        assert_equal "Nothing is decided yet. S$40 of this payment already went back at Airwallex. Choose again: only the rest is sent.", refused { decide("refunded-30") }
        assert_equal [ false, 0, 4000 ], [ @disagreement.reload.decided?, CardRefund.count, card_got(fake) ]

        back = GiveBack.new(lesson.reload, now: Time.current, by_hand_cents: 4000)
        assert_equal [ "1 h (all of it): S$40 to Sarah's card", 30 ], [ back.choices.first.last, back.choices.last.first ]
        assert_equal "Pick how much of the lesson goes back.", refused { decide_seeing(4000, "refunded-25") }
        assert_equal false, @disagreement.reload.decided?
        decide_seeing(4000, "refunded-60")
        2.times { CardRefundsJob.perform_now }
        assert_equal [ 4000, 8000 ], [ refund.amount_cents, card_got(fake) ]
        # Staff said that HiCoach pays the hand-made S$40.
        assert_equal before + 7612 - 4000, wallet_cents
      end
    end

    test "given back by hand twice, the second while staff choose: they are told again, and Sarah never gets more than was decided" do
      with_payments do |fake|
        before = wallet_cents
        teach
        disagree
        by_hand(fake, 1500)
        assert_match(/S\$15 of this payment already went back/, refused { decide("refunded-60") })
        by_hand(fake, 1000)
        assert_match(/S\$25 of this payment already went back/, refused { decide_seeing(1500, "refunded-60") })
        assert_equal [ false, 0 ], [ @disagreement.reload.decided?, CardRefund.count ]
        # Half of the lesson is S$40, and S$25 of it is there already.
        decide_seeing(2500, "refunded-30", at: "2026-12-15 15:01")
        2.times { CardRefundsJob.perform_now }
        assert_equal [ 1500, 4000, before + 7612 - 1500 ], [ refund.amount_cents, card_got(fake), wallet_cents ]
      end
    end

    test "given back by hand before the decision, and once more before the rest is sent: the rest isn't sent" do
      with_payments do |fake|
        teach
        disagree
        by_hand(fake, 1500)
        decide_seeing(1500, "refunded-60")
        travel 1.minute
        by_hand(fake, 2000)
        2.times { CardRefundsJob.perform_now }
        assert_equal [ 6500, "failed", 3500 ], [ refund.amount_cents, refund.status, card_got(fake) ]
        assert_match(/\AS\$20 of this payment was given back at Airwallex by hand/, refund.failure_reason)
        # A second run that had it on its list from before finds it stopped.
        Payments::SendRefund.new(refund).call
        assert_empty Notification.where(kind: "refund_failed"), "staff look at it, and Sarah isn't told that it couldn't be sent"

        line = ->(user) { Student::PaymentLine.new(Lesson.find(lesson.id), user).call }
        why = "because money from this payment already went back another way"
        page = -> { Page.new(Lesson.find(lesson.id), side: "student", viewer: sarah, now: Time.current).line }
        coach_note = -> { Coach::LessonDetails.new(lesson.coach_profile, Lesson.find(lesson.id), now: Time.current).call.dig(:payment, :note) }
        assert_includes page.call, "S$65 isn't sent to your card for now, #{why}. HiCoach checks what is still due to you."
        assert_includes line.call(sarah), "S$80 charged to your card, S$15 went back, S$65 isn't sent for now, #{why}"
        assert_includes coach_note.call, "S$65 isn't sent to Sarah's card for now, #{why}. It stays off your wallet, for Sarah."
        [ page.call, line.call(sarah), coach_note.call ].each { assert_no_match(/couldn't be sent back/, _1) }

        travel 1.hour
        Payments::SendRefund.by_hand!(refund, hicoach_paid_cents: refund.amount_cents, by: staff, note: "Gave the other S$45 back at Airwallex", now: Time.current)
        assert_includes page.call, "S$65 was settled another way."
        assert_includes line.call(sarah), "S$65 was settled another way"
        assert_includes coach_note.call, "HiCoach settled S$65 for Sarah another way. It stays off your wallet."
      end
    end

    # Airwallex answers "nothing went back" when staff decide, and a refund is made there before HiCoach has saved its own.
    test "given back by hand between Airwallex's answer and the decision: it isn't sent" do
      with_payments do |fake|
        teach
        disagree
        asked = Payments::RefundedByHand.method(:cents)
        answered = lambda do |*args, **since|
          asked.call(*args, **since).tap do
            by_hand(fake, 4000) if fake.refunds.empty?
            travel 2.seconds
          end
        end
        Payments::RefundedByHand.stub(:cents, answered) { decide("refunded-30") }
        2.times { CardRefundsJob.perform_now }
        assert_equal [ "failed", 4000 ], [ refund.status, card_got(fake) ]
      end
    end

    test "a refund by hand that Airwallex is still sending: nothing is decided until it is accepted, or fails" do
      with_payments do |fake|
        teach
        disagree
        id = by_hand(fake, 4000)
        fake.refund_becomes(id, "RECEIVED")
        assert_equal "Nothing is decided yet. Airwallex is still sending S$40 that somebody gave back there. Try again once it shows as accepted.",
                     refused { decide_seeing(4000, "refunded-60") }
        assert_equal [ false, 0 ], [ @disagreement.reload.decided?, CardRefund.count ]
        fake.refund_becomes(id, "FAILED")
        decide("refunded-30")
        CardRefundsJob.perform_now
        assert_equal [ 4000, 4000 ], [ refund.amount_cents, card_got(fake) ]
      end
    end

    # Two refunds of one payment (S$30 and S$20) that both failed. by: what somebody then gives back at Airwallex. The first
    # is marked settled, and the second sent again.
    def second_of_two(fake, by:)
      teach
      payment = lesson.card_payments.sole
      first, second = [ 3000, 2000 ].map { payment.card_refunds.create!(amount_cents: _1) }
      fake.refuse_refund = true
      CardRefundsJob.perform_now
      fake.refuse_refund = false
      travel 1.hour
      by.each { by_hand(fake, _1) }
      Payments::SendRefund.by_hand!(first.reload, note: "Checked at Airwallex", hicoach_paid_cents: first.amount_cents, by: staff, now: Time.current)
      Payments::SendRefund.again!(second.reload, by: staff)
      CardRefundsJob.perform_now
      [ second.reload.status, card_got(fake), payment ]
    end

    test "of two failed refunds the first is given back by hand and marked settled: the second is sent, and so is a later one" do
      with_payments do |fake|
        status, got, payment = second_of_two(fake, by: [ 3000 ])
        assert_equal [ "sent", 5000 ], [ status, got ]
        third = payment.card_refunds.create!(amount_cents: 1000)
        CardRefundsJob.perform_now
        assert_equal [ "sent", 6000 ], [ third.reload.status, card_got(fake) ]
      end
    end

    test "of two failed refunds both are given back by hand and only the first is marked: the second isn't sent too" do
      with_payments { |fake| assert_equal [ "failed", 5000 ], second_of_two(fake, by: [ 3000, 2000 ]).first(2) }
    end

    test "of two failed refunds the first is settled outside Airwallex, then the second given back there: it isn't sent too" do
      with_payments do |fake|
        status, _, payment = second_of_two(fake, by: [])
        assert_equal "sent", status
        third = payment.card_refunds.create!(amount_cents: 1000)
        by_hand(fake, 1000)
        CardRefundsJob.perform_now
        assert_equal [ "failed", 3000 ], [ third.reload.status, card_got(fake) ]
      end
    end

    # What each side reads once it is decided.
    def read(side) = Page.new(lesson.reload, side: side, viewer: side == "coach" ? daniel.user : sarah, now: Time.current).line

    # What the student reads on the lesson and in History, and the coach on the lesson.
    def lines
      line = Student::PaymentLine.new(lesson.reload, sarah)
      [ line.call, line.short, Coach::LessonDetails.new(lesson.coach_profile, Lesson.find(lesson.id), now: Time.current).call.dig(:payment, :note) ]
    end

    test "half was given back by hand and half is right: staff can say so, nothing more is sent, and both sides read what went back" do
      with_payments do |fake|
        before = wallet_cents
        teach
        disagree
        by_hand(fake, 4000)
        refused { decide("refunded-30") }
        back = GiveBack.new(lesson.reload, now: Time.current, by_hand_cents: 4000)
        assert_equal [ 30, "30 min: nothing more to send, S$40 went back already" ], back.choices.last
        decide_seeing(4000, "refunded-30")
        CardRefundsJob.perform_now
        assert_equal [ 0, 4000, before + 7612 ], [ CardRefund.count, card_got(fake), wallet_cents ]
        assert_equal "HiCoach looked into it. S$40 already went back to your card.", read("student")
        assert_equal "HiCoach looked into it. S$40 already went back to Sarah's card. HiCoach pays it, so nothing comes off your wallet for it.", read("coach")
        assert_equal [ "S$80 charged to your card, S$40 went back", "S$80, S$40 back", "S$40 went back to Sarah's card." ], lines
        month = Student::PaymentHistory.new(sarah).months.sole
        assert_equal [ "Total S$40", "Sent back", -4000 ], [ month.total_line, *month.rows.min_by(&:cents).then { [ _1.lines.last, _1.cents ] } ]
      end
    end

    { "refunded-60" => [ 8000, "S$65 goes back to Sarah's card and comes off your wallet. " ], "refunded-30" => [ 4000, "S$25 goes back to Sarah's card and comes off your wallet. " ],
      "unchanged" => [ 1500, "" ] }.each do |choice, (off, rest)|
      test "Daniel pays the S$15 given back by hand, #{choice}: staff have to say so, and it comes off his wallet once" do
        with_payments do |fake|
          before = wallet_cents
          teach
          disagree
          by_hand(fake, 1500)
          assert_equal "Say who pays the S$15 that already went back at Airwallex.", refused { decide_seeing(1500, choice, paid_by: nil) }
          assert_equal false, @disagreement.reload.decided?
          decide_seeing(1500, choice, paid_by: "coach")
          2.times { CardRefundsJob.perform_now }
          assert_equal [ before + 7612 - off, off, 1500 ], [ wallet_cents, card_got(fake), @disagreement.reload.by_hand_coach_cents ]
          assert_equal fake.refunds.keys.first(1), @disagreement.by_hand_refund_ids
          assert_operator read("coach"), :end_with?, "#{rest}S$15 already went back to Sarah's card. It comes off your wallet."
          assert_no_match(/wallet/, read("student"))
          assert_equal [ 8000 - off ] * 2, [ Admin::Students::Page.new(sarah, now: Time.current).spent_cents, Student::PaymentHistory.new(sarah).months.sole.cents ]
        end
      end
    end

    test "Daniel paid what was given back by hand, and then the bank takes all S$80: S$80 is off his wallet in all, and what he gave back stays off when it is won" do
      with_payments do |fake|
        before = wallet_cents
        teach
        disagree
        by_hand(fake, 4000)
        decide_seeing(4000, "refunded-30", paid_by: "coach")
        paid = lesson.card_payments.sole
        fake.dispute_becomes("dst_1", intent_id: paid.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 8000)
        2.times { Payments::Chargeback.new("dst_1", now: Time.current).call }
        assert_equal before + 7612 - 8000, wallet_cents
        fake.dispute_becomes("dst_1", intent_id: paid.intent_id, stage: "CHARGEBACK", status: "WON", amount_cents: 8000)
        Payments::Chargeback.new("dst_1", now: Time.current).call
        # M234: staff's answer stands.
        2.times { Payments::Chargeback.new("dst_1", now: Time.current).call }
        assert_equal [ before + 7612 - 4000, 4000 ], [ wallet_cents, @disagreement.reload.by_hand_coach_cents ]
        assert_operator read("coach"), :end_with?, "S$40 already went back to Sarah's card. It comes off your wallet."
      end
    end

    # Staff's answer and the bank's dispute, in both orders: how much is off Daniel's wallet while the bank has the money,
    # and once it is won (M234).
    [ [ 8000, "coach", 8000, 4000 ], [ 5000, "coach", 8000, 4000 ], [ 3000, "coach", 7000, 4000 ],
      [ 8000, "hicoach", 8000, 0 ], [ 5000, "hicoach", 5000, 0 ] ].each do |disputed, paid_by, off, off_when_won|
      %w[decided disputed].each do |first|
        test "S$40 given back by hand that #{paid_by} pays and a dispute of S$#{disputed / 100}, #{first} first: the same comes off Daniel" do
          with_payments do |fake|
            before = wallet_cents + 7612
            teach
            disagree
            by_hand(fake, 4000)
            bank = lambda do |status|
              fake.dispute_becomes("dst_1", intent_id: lesson.card_payments.sole.intent_id, stage: "CHARGEBACK", status: status, amount_cents: disputed)
              2.times { Payments::Chargeback.new("dst_1", now: Time.current).call }
            end
            steps = [ -> { decide_seeing(4000, "unchanged", paid_by: paid_by) }, -> { bank.call("REQUIRES_RESPONSE") } ]
            (first == "decided" ? steps : steps.reverse).each(&:call)
            assert_equal before - off, wallet_cents
            assert_match(/never more than the payment comes off your wallet/, read("coach")) if paid_by == "coach"
            bank.call("WON")
            assert_equal before - off_when_won, wallet_cents
            assert_operator read("coach"), :end_with?, paid_by == "coach" ? "It comes off your wallet." : "nothing comes off your wallet for it."
            bank.call("LOST")
            assert_equal before - off, wallet_cents
          end
        end
      end
    end

    test "staff's answer after the bank took the money leaves a withdrawal alone, and the coach isn't told of a dispute again" do
      with_payments do |fake|
        teach
        disagree
        by_hand(fake, 4000)
        fake.dispute_becomes("dst_1", intent_id: lesson.card_payments.sole.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 8000)
        Payments::Chargeback.new("dst_1", now: Time.current).call
        coach = lesson.coach_profile
        CoachEarning.create!(coach_profile: coach, source: "promo_code", amount_cents: [ -wallet_cents, 0 ].max + 5000, earned_at: 3.days.ago)
        asked = Withdrawal.create!(coach_profile: coach, amount_cents: 5000, requested_at: Time.current, paid_on: Date.current + 5, status: "requested")
        told = -> { Notification.where(user: coach.user, kind: %w[lesson_charge_disputed lesson_dispute_returned]).count }
        assert_no_difference(told) { decide_seeing(4000, "unchanged", paid_by: "coach") }
        assert_equal [ 5000, 0 ], asked.reload.values_at(:amount_cents, :reduced_cents)
      end
    end

    test "leaving a lesson as it is on a page that doesn't know of S$40 given back by hand: staff are told, and asked who pays" do
      with_payments do |fake|
        teach
        disagree
        by_hand(fake, 4000)
        assert_equal "Nothing is decided yet. S$40 of this payment already went back at Airwallex. Say who pays it.", refused { decide("unchanged") }
        assert_equal false, @disagreement.reload.decided?
      end
    end

    test "leaving a lesson as it is, an amount Airwallex doesn't show comes off nobody" do
      with_payments do
        before = wallet_cents
        teach
        disagree
        assert_equal "Nothing is decided yet. What went back at Airwallex has changed. Choose again.", refused { decide_seeing(4000, "unchanged", paid_by: "coach") }
        decide_seeing(0, "unchanged", paid_by: "coach")
        assert_equal [ before + 7612, nil ], [ wallet_cents, @disagreement.reload.by_hand_coach_cents ]
      end
    end

    test "part was given back by hand and the rest is sent, or the lesson stays as it is: both sides read of both" do
      with_payments do |fake|
        teach
        disagree
        by_hand(fake, 1500)
        staff
        Disagreement.transaction do
          decide_seeing(1500, "unchanged")
          assert_equal "HiCoach looked into it and the lesson stays as it is. S$15 already went back to your card.", read("student")
          raise ActiveRecord::Rollback
        end
        decide_seeing(1500, "refunded-30")
        assert_equal "HiCoach looked into it. S$25 goes back to your card. The bank can take some days to show it. S$15 already went back to your card.", read("student")
        assert_equal "HiCoach looked into it. S$25 goes back to Sarah's card and comes off your wallet. S$15 already went back to Sarah's card. HiCoach pays it, so nothing comes off your wallet for it.", read("coach")
        assert_equal [ "S$80 charged to your card, S$15 went back, S$25 is going back", "S$80, S$15 back, S$25 going back", "S$25 is going back to Sarah's card." ], lines
        CardRefund.sole.update!(status: "failed", failure_reason: "Airwallex wouldn't make the refund")
        assert_equal [ "S$80 charged to your card, S$15 went back, S$25 couldn't be sent back", "S$80, S$15 back", "S$25 couldn't be sent back to Sarah's card. It stays off your wallet, for Sarah." ], lines
        CardRefund.sole.update!(status: "done")
        assert_equal [ "S$80 charged to your card, S$40 went back", "S$80, S$40 back", "S$40 went back to Sarah's card." ], lines
      end
    end

    test "all of it given back by hand leaves nothing to send, and one that failed there doesn't count" do
      with_payments do |fake|
        teach
        disagree
        id = by_hand(fake, 8000)
        refused { decide("refunded-60") }
        assert_equal [ [ 60, "1 h (all of it): nothing more to send, S$80 went back already" ] ], GiveBack.new(lesson.reload, now: Time.current, by_hand_cents: 8000).choices
        fake.refund_becomes(id, "FAILED")
        decide("refunded-60")
        CardRefundsJob.perform_now
        assert_equal 8000, card_got(fake)
      end
    end

    test "given back by hand after it was decided, or while it waits to be sent again: it isn't sent" do
      with_payments do |fake|
        teach
        disagree
        decide("refunded-30")
        travel_to t("2026-12-15 15:10")
        fake.refuse_refund = true
        CardRefundsJob.perform_now
        fake.refuse_refund = false
        by_hand(fake, 4000)
        Payments::SendRefund.again!(refund, by: staff)
        CardRefundsJob.perform_now
        assert_equal [ "failed", 4000 ], [ refund.status, card_got(fake) ]
        assert_match(/\AS\$40 of this payment was given back at Airwallex by hand and wasn't counted here, so this wasn't sent/, refund.failure_reason)
      end
    end

    test "Airwallex can't be asked: nothing is decided, not even to leave the lesson as it is, as money may have gone back there" do
      with_payments do |fake|
        teach
        disagree
        fake.down = true
        assert_raises(Payments::Unavailable) { decide("refunded-30") }
        assert_equal [ false, 0 ], [ @disagreement.reload.decided?, CardRefund.count ]
        assert_raises(Payments::Unavailable) { decide("unchanged") }
        assert_equal false, @disagreement.reload.decided?
      end
    end

    test "a distance charge that paid for nothing, given back by hand, takes nothing off the lesson's own money" do
      with_payments do |fake|
        teach
        disagree
        LeftOverPayment.create!(card_payment: lesson.card_payments.sole, amount_cents: 1000, why: LeftOverPayment::DISTANCE)
        by_hand(fake, 1000)
        decide("refunded-60")
        CardRefundsJob.perform_now
        assert_equal [ 7000, 8000 ], [ refund.amount_cents, card_got(fake) ]
      end
    end

    test "a refund whose answer was lost isn't sent twice" do
      with_payments do |fake|
        teach
        disagree
        decide("refunded-60")
        fake.lose_answer = true
        CardRefundsJob.perform_now
        assert_equal "starting", refund.status
        fake.lose_answer = false
        CardRefundsJob.perform_now
        assert_equal [ "sent", 1 ], [ refund.status, fake.refunds.size ]
      end
    end

    test "a refund whose answer was lost, and that Airwallex's list then misses, isn't called failed: staff would send the money another way too" do
      with_payments do |fake|
        teach
        disagree
        decide("refunded-30")
        fake.lose_answer = true
        CardRefundsJob.perform_now
        fake.lose_answer = false
        fake.stub(:find_refund, nil) do
          2.times { CardRefundsJob.perform_now }
          assert_equal [ "starting", nil, [ 4000 ] ], [ refund.status, refund.failure_reason, fake.refunds.values.map { _1[:amount_cents] } ]
          assert_raises(Admin::Refused) { Payments::SendRefund.by_hand!(refund, note: "Sent by PayNow", hicoach_paid_cents: refund.amount_cents, by: staff, now: Time.current) }
        end
        CardRefundsJob.perform_now
        assert_equal [ "sent", 1 ], [ refund.status, fake.refunds.size ]
      end
    end

    # A refund Airwallex made, whose answer was lost and that is then called failed.
    def failed_though_made(fake)
      teach
      disagree
      decide("refunded-30")
      fake.lose_answer = true
      CardRefundsJob.perform_now
      fake.lose_answer = false
      fake.refuse_refund = true
      fake.stub(:find_refund, nil) { CardRefundsJob.perform_now }
    end

    test "staff settle by hand a refund that Airwallex had made and sent after all: she hears that it went back" do
      with_payments do |fake|
        failed_though_made(fake)
        assert_equal 1, Notification.where(user: sarah, kind: "refund_failed").count
        fake.refund_becomes(fake.refunds.keys.sole, "SETTLED")
        travel 31.minutes
        assert_raises(Admin::Refused) { Payments::SendRefund.by_hand!(refund, note: "Sent by PayNow", hicoach_paid_cents: refund.amount_cents, by: staff, now: Time.current) }
        CardRefundsJob.perform_now
        assert_equal "done", refund.status
        assert_equal [ "Refund sent" ], Notification.where(user: sarah, kind: "refund_sent").map(&:title)
      end
    end

    test "a refund that isn't sent because her bank has the payment: the coach reads of the dispute, not that HiCoach sorts the refund out" do
      with_payments do |fake|
        teach
        disagree
        decide("refunded-30")
        refund.card_payment.card_disputes.create!(airwallex_id: "dsp_1", stage: "RFI", status: "CHALLENGED", amount_cents: 8000, opened_at: Time.current)
        CardRefundsJob.perform_now
        assert_equal [ "failed", Payments::SendRefund::DISPUTED ], [ refund.status, refund.failure_reason ]
        assert_empty Notification.where(kind: "student_refund_failed")
        assert_empty fake.refunds
      end
    end

    # The refund is made, its answer is lost and Airwallex's list doesn't show it; then another no ends it.
    { "Airwallex's other no" => ->(fake, _) { fake.refuse_refund = true },
      "the student's bank asking about the payment" => ->(_, payment) { payment.card_disputes.create!(airwallex_id: "dsp_1", stage: "RFI", status: "CHALLENGED", amount_cents: 8000, opened_at: Time.current) } }.each do |what, ends|
      test "a refund nobody heard of, then #{what}: it can't be settled by hand as well" do
        with_payments do |fake|
          teach
          disagree
          decide("refunded-30")
          fake.lose_answer = true
          CardRefundsJob.perform_now
          fake.lose_answer = false
          ends.call(fake, refund.card_payment)
          fake.stub(:find_refund, nil) { CardRefundsJob.perform_now }
          assert_equal [ "failed", nil ], [ refund.status, refund.airwallex_id ]

          settle = -> { assert_raises(Admin::Refused) { Payments::SendRefund.by_hand!(refund, note: "Sent by PayNow", hicoach_paid_cents: refund.amount_cents, by: staff, now: Time.current) }.message }
          assert_match(/\AAirwallex may still have made this refund\. It can be marked as settled from /, settle.call)
          travel 31.minutes
          fake.stub(:find_refund, ->(*) { raise Payments::Unavailable, "down" }) { assert_match(/\AAirwallex couldn't be reached.+Nothing was marked/, settle.call) }
          assert_match(/\AAirwallex made this refund after all/, settle.call)
          assert_equal [ "sent", nil, [ 4000 ] ], [ refund.status, refund.settled_at, fake.refunds.values.map { _1[:amount_cents] } ]
        end
      end
    end

    test "a refund whose number Airwallex calls used, with nothing to show for it after a day, is for staff, who can settle it by hand" do
      with_payments do |fake|
        teach
        disagree
        decide("refunded-30")
        fake.define_singleton_method(:create_refund) { |*, **| raise Payments::Unavailable.new("used", code: "duplicate_request", status: 400) }
        CardRefundsJob.perform_now
        travel 23.hours
        CardRefundsJob.perform_now
        assert_equal "starting", refund.status
        travel 2.hours
        CardRefundsJob.perform_now
        assert_equal [ "failed", Payments::NOTHING_SHOWN, 1 ], [ refund.status, refund.failure_reason, CardRefund.waiting_for_staff.count ]
        travel 31.minutes
        Payments::SendRefund.by_hand!(refund, note: "Not at Airwallex. Refunded there by hand.", hicoach_paid_cents: refund.amount_cents, by: staff, now: Time.current)
        assert refund.settled_by_hand?
      end
    end

    # Runs `other` in the middle of the decision: after staff's choice is checked, before what is owed is let go.
    def meanwhile(other)
      real = Credits::Settle.method(:new)
      Credits::Settle.stub(:new, ->(*args, **options) { other.call; real.call(*args, **options) }) { yield }
    end

    # On one connection the payment is undone with the refused decision, so only the refusal shows here; that
    # the payment stays is shown on two connections (Payments::UnpaidLocksTest).
    test "Sarah pays the unpaid lesson while staff decide: refused, and it isn't marked as owed to nobody" do
      with_payments do |fake|
        owed = teach_unpaid(fake)
        disagree
        said = meanwhile(-> { Payments::Unpaid.pay(sarah, now: Time.current) }) { refused { decide("refunded-60") } }
        assert_equal GiveBack::CHANGED, said
        assert_not @disagreement.reload.decided?
        assert_nil owed.reload.paid_to
      end
    end

    # A row from before the charge marked what was owed paid itself: the card took the money, and the lesson
    # still reads as owed. Letting it go would keep Sarah's S$80 and tell her she owes nothing.
    test "the card paid the unpaid lesson but it still reads as owed: refused, and it isn't marked as owed to nobody" do
      with_payments do |fake|
        owed = teach_unpaid(fake)
        Payments::Unpaid.pay(sarah, now: Time.current)
        owed.update_columns(paid_at: nil)
        disagree
        assert_equal GiveBack::CHANGED, refused { decide("refunded-60") }
        assert_nil owed.reload.paid_to
      end
    end

    test "HiCoach covers Daniel for the unpaid lesson while staff decide: refused, so his pay isn't left with him" do
      with_payments do |fake|
        owed = teach_unpaid(fake)
        disagree
        before = wallet_cents
        said = meanwhile(-> { Payments::Unpaid.cover(owed, by: staff, now: Time.current) }) { refused { decide("refunded-60") } }
        assert_equal GiveBack::CHANGED, said
        assert_not owed.reload.paid?
        # Decided again, with the cover seen: it comes off his wallet.
        decide("refunded-60")
        assert_equal [ before, "nobody" ], [ wallet_cents, owed.reload.paid_to ]
      end
    end

    # M140 with M177.
    test "Daniel paid the S$80 given back by hand, HiCoach made up S$40 of it, and the bank takes the S$80 too: S$80 is off Daniel in all" do
      with_payments do |fake|
        before = wallet_cents
        teach
        disagree
        by_hand(fake, 8000)
        decide_seeing(8000, "unchanged", paid_by: "coach")
        make_up("40")
        assert_equal before + 7612 - 4000, wallet_cents
        fake.dispute_becomes("dst_1", intent_id: lesson.card_payments.sole.intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 8000)
        2.times { Payments::Chargeback.new("dst_1", now: Time.current).call }
        assert_equal before + 7612 - 8000, wallet_cents
        assert_equal "S$40 of it off the coach's wallet; S$80 of this payment was already refunded to the card, so the student gets S$160 back for the " \
                     "S$80 they paid; HiCoach bears S$40", Payments::Chargeback.note(CardDispute.sole)
        # Won: what the bank had taken comes back. Daniel still pays the S$80, and HiCoach S$40 of it (M234).
        fake.dispute_becomes("dst_1", intent_id: lesson.card_payments.sole.intent_id, stage: "CHARGEBACK", status: "WON", amount_cents: 8000)
        2.times { Payments::Chargeback.new("dst_1", now: Time.current).call }
        assert_equal before + 7612 - 4000, wallet_cents
      end
    end
  end
end
