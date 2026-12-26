require "test_helper"
require "minitest/mock"
require_relative "../admin/admin_test_helper"

# A student disputes with their bank the one payment that took a month of a weekly class (paid before monthly payments
# were taken out). HiCoach's staff settle it by hand (spec, "Monthly subscriptions"): it is recorded and staff are told,
# and no money moves by itself. Marcus paid S$108 on Sat 12 Dec for Daniel's Wednesday class: 16, 23 and 30 Dec, S$36
# each, S$34.03 of it Daniel's.
class ClassMonthDisputeTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  SECRET = "whsec_for_tests".freeze

  def coach = coach_profiles(:daniel)
  def marcus = users(:marcus)

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    form = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: true, location_name: "Kallang Tennis Centre", capacity: 4,
             min_students: 1, title: "Beginners' clinic", rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 } } }
    travel_to t("2026-12-12 08:45")
    @series = GroupClasses::Create.new(coach, ActionController::Parameters.new(form), now: Time.current).call.group_class_series
    give_card(marcus)
  end

  # What Airwallex says of the dispute now, and its message arriving, twice.
  def bank_says(stage, status, name = "requires_response")
    @airwallex.dispute_becomes("dst_1", intent_id: @month.intent_id, stage: stage, status: status, amount_cents: 10_800, respond_by: t("2026-12-24 10:00"))
    2.times do
      body = { id: "evt_1", name: "payment_dispute.#{name}", data: { object: { id: "dst_1" } } }.to_json
      stamp = (Time.current.to_f * 1000).to_i.to_s
      Payments::Webhook.stub(:secret, SECRET) do
        post "/webhooks/airwallex", params: body, headers: { "CONTENT_TYPE" => "application/json", "x-timestamp" => stamp,
                                                             "x-signature" => OpenSSL::HMAC.hexdigest("SHA256", SECRET, stamp + body) }
      end
      assert_response :ok
    end
  end

  # The month paid, its first class over and Daniel paid for it, on Thu 17 Dec.
  def month_partly_used
    with_payments do |airwallex|
      @airwallex = airwallex
      @month = give_month(@series, learner: learners(:marcus), payer: marcus, now: Time.current)
      travel_to(t("2026-12-17 10:00"))
      ClassPaymentsJob.perform_now
      yield
    end
  end

  def disputes_page
    sign_in_staff
    get admin_disputes_path
    assert_response :ok
    css_select("tbody tr").map { _1.text.squish }
  end

  test "the dispute is recorded and staff read what it is of, and no money moves: not the coach's, not the student's" do
    month_partly_used do
      before = [ CoachEarning.count, Coach::Wallet.available_cents(coach, Time.current), Notification.count, UnpaidCharge.count, CardRefund.count ]
      bank_says("RFI", "REQUIRES_RESPONSE")
      dispute = CardDispute.sole
      assert_equal [ @month, 10_800, marcus, coach, false ], [ dispute.class_month, dispute.amount_cents, dispute.payer, dispute.coach_profile, dispute.money_taken? ]
      assert_no_match "by hand", disputes_page.sole

      bank_says("CHARGEBACK", "REQUIRES_RESPONSE")
      row = disputes_page.sole
      assert_includes response.body, "Disputes (1)"
      [ "Month of a weekly class: Beginners' clinic, December 2026", "Marcus", "Daniel Reyes", "Needs HiCoach's answer", "Thu 24 Dec 2026, 10:00 am",
        "S$108 (wait until the dispute is over, then settle it by hand. 1 of its 3 classes is over, and S$34.03 for it went to the coach's wallet)" ].each { assert_includes row, _1 }
      assert_select "a", text: "Evidence", count: 0

      bank_says("CHARGEBACK", "LOST", "lost")
      assert_includes disputes_page.sole, "S$108 (settle it by hand. 1 of"
      assert_equal before, [ CoachEarning.count, Coach::Wallet.available_cents(coach, Time.current), Notification.count, UnpaidCharge.count, CardRefund.count ]
      get evidence_admin_dispute_path(dispute)
      assert_response :not_found
    end
  end

  test "won: nothing is left to settle" do
    month_partly_used do
      bank_says("CHARGEBACK", "WON", "won")
      assert_includes disputes_page.sole, "Won: the money is back"
      assert_no_match "by hand", response.body[/<tbody>.*/m]
    end
  end

  test "a month paid before monthly payments were dropped (M123): the coach is still paid for the classes to come, and one they cancel isn't refunded while the bank has the payment" do
    month_partly_used do
      bank_says("CHARGEBACK", "REQUIRES_RESPONSE")
      assert_includes disputes_page.sole, "1 of its 3 classes is over"
      assert_select ".admin-hint", text: /Wait until the dispute is over, then\s+settle it by hand\. A class they cancel isn't refunded while the dispute is open/

      cancelled = @month.shares.map(&:group_class).find { _1.starts_at.to_date == Date.new(2026, 12, 23) }
      GroupClasses::Cancel.new(coach, cancelled, scope: "this_class", reason: "other", detail: nil, note: nil, now: Time.current).call
      told = -> { Push::Words.for(Notification.where(user: marcus, kind: "class_cancelled").sole).body }
      waits = "S$36 of the month you paid can't go back to your card while your bank looks at your dispute."
      assert_includes told.call, waits
      ClassPaymentsJob.perform_now
      CardRefundsJob.perform_now
      assert_includes GroupClasses::Page.new(cancelled.reload, marcus, now: Time.current).intro, waits
      assert_equal [ [ 3600, "failed" ] ], @month.card_refunds.pluck(:amount_cents, :status)
      assert_empty @airwallex.refunds
      row = disputes_page.sole
      assert_includes row, "1 of its 2 classes is over, and S$34.03 for it went to the coach's wallet"
      assert_no_match "already refunded", row
      get admin_disagreements_path
      assert_includes CGI.unescapeHTML(response.body), "Marcus disputed this payment with the bank, so S$36 can't be sent now"
      assert_select "form[action='#{month_refund_again_admin_disagreements_path(@month.card_refunds.sole.id)}']", count: 0

      travel_to(t("2026-12-30 09:05"))
      ClassPaymentsJob.perform_now
      assert_equal [ 3403, 3403 ], coach.coach_earnings.where(source: "class_month").pluck(:amount_cents)
      assert_empty coach.coach_earnings.where(source: "chargeback"), "the dispute takes nothing off the wallet"
      assert_includes disputes_page.sole, "2 of its 2 classes are over, and S$68.06 for them went to the coach's wallet"
    end
  end

  test "a class of a disputed month that the coach cancels goes back once: staff wait for the end, then send it or settle it by hand" do
    month_partly_used do
      bank_says("CHARGEBACK", "REQUIRES_RESPONSE")
      cancelled = @month.shares.map(&:group_class).find { _1.starts_at.to_date == Date.new(2026, 12, 23) }
      GroupClasses::Cancel.new(coach, cancelled, scope: "this_class", reason: "other", detail: nil, note: nil, now: Time.current).call
      ClassPaymentsJob.perform_now
      CardRefundsJob.perform_now
      refund = @month.card_refunds.sole
      staff = sign_in_approver
      again, by_hand = month_refund_again_admin_disagreements_path(refund.id), refund_by_hand_admin_disagreements_path(refund.id)
      get admin_disagreements_path
      assert_select "form[action='#{again}'], form[action='#{by_hand}']", count: 0
      post by_hand, params: { note: "Paid by PayNow", hicoach_paid: "yes", paid: "36" }
      assert_match(/Wait until the dispute is over/, flash[:alert])

      page = -> { GroupClasses::Page.new(cancelled.reload, marcus, now: Time.current).intro }
      bank_says("CHARGEBACK", "WON", "won")
      assert_includes page.call, "S$36 of the month you paid couldn't be sent back to your card."
      get admin_disagreements_path
      assert_select "form[action='#{again}']", count: 1
      # Settled by hand only half an hour after it failed (Payments::SendRefund.settle_from).
      assert_select "form[action='#{by_hand}']", count: 0
      assert_match(/Don't pay Marcus another way before/, response.body)
      travel 31.minutes
      get admin_disagreements_path
      assert_select "form[action='#{by_hand}']", count: 1

      bank_says("CHARGEBACK", "LOST", "lost")
      assert_includes page.call, "S$36 of the month you paid isn't sent to your card, because your bank gave you S$108 of that payment back."
      post by_hand, params: { note: "The bank gave back all of it.", hicoach_paid: "no" }
      assert_equal staff, refund.reload.settled_by
      assert_includes page.call, "S$36 of the month you paid was settled another way."
      post again
      assert_equal "That refund isn't waiting to be sent again.", flash[:alert]
      assert_empty @airwallex.refunds
    end
  end

  test "HiCoach accepted the bank's enquiry about the month: staff's page opens and says how to settle a class the coach cancelled" do
    month_partly_used do
      bank_says("RFI", "ACCEPTED", "accepted")
      cancelled = @month.shares.map(&:group_class).find { _1.starts_at.to_date == Date.new(2026, 12, 23) }
      GroupClasses::Cancel.new(coach, cancelled, scope: "this_class", reason: "other", detail: nil, note: nil, now: Time.current).call
      ClassPaymentsJob.perform_now
      CardRefundsJob.perform_now
      assert_equal [ [ 3600, "failed" ] ], @month.card_refunds.pluck(:amount_cents, :status)
      assert_empty @airwallex.refunds
      sign_in_staff
      get admin_disagreements_path
      assert_response :ok
      assert_includes CGI.unescapeHTML(response.body), "HiCoach accepted the bank's enquiry about this payment at Airwallex, and its refund is made there, so S$36 can't be sent from here"
    end
  end

  test "a class refunded before the bank took the month, and another cancelled after: the student is told that the second isn't sent" do
    month_partly_used do
      second, third = @month.shares.map(&:group_class).select { _1.status == "open" && _1.starts_at.future? }.sort_by(&:starts_at)
      cancel = ->(one) { GroupClasses::Cancel.new(coach, one, scope: "this_class", reason: "other", detail: nil, note: nil, now: Time.current).call }
      told = -> { Push::Words.for(Notification.where(user: marcus, kind: "class_cancelled").order(:created_at).last).body }
      cancel.call(second)
      assert_includes told.call, "S$36 of the month you paid goes back to your card."
      ClassPaymentsJob.perform_now
      CardRefundsJob.perform_now
      assert_equal 1, @airwallex.refunds.size

      bank_says("CHARGEBACK", "REQUIRES_RESPONSE")
      travel 1.minute # so that the second notice is the last one
      cancel.call(third)
      assert_includes told.call, "S$36 of the month you paid can't go back to your card while your bank looks at your dispute."
      ClassPaymentsJob.perform_now
      CardRefundsJob.perform_now
      assert_equal 1, @airwallex.refunds.size
    end
  end

  test "every class of it cancelled by the coach: said instead of a count" do
    with_payments do |airwallex|
      @airwallex = airwallex
      @month = give_month(@series, learner: learners(:marcus), payer: marcus, now: Time.current)
      GroupClasses::Cancel.new(coach, @month.first_class, scope: "all_later", reason: "other", detail: nil, note: nil, now: Time.current).call
      bank_says("CHARGEBACK", "REQUIRES_RESPONSE")
      assert_includes disputes_page.sole, "S$108 (wait until the dispute is over, then settle it by hand. The coach cancelled every class of it)"
    end
  end

  test "money that already went back to the card for a cancelled class is said, as for a lesson" do
    month_partly_used do
      @month.card_refunds.create!(amount_cents: 3600, status: "done")
      @month.card_refunds.create!(amount_cents: 3600, status: "failed")
      bank_says("CHARGEBACK", "REQUIRES_RESPONSE")
      assert_includes disputes_page.sole, "S$36 of this payment was already refunded to the card, so the student gets S$144 back for the S$108 they paid: look at it by hand"
    end
  end

  test "it counts where any open dispute does: the student can't close, and what they spent leaves it out" do
    month_partly_used do
      assert_equal 10_800, Admin::Students::Page.new(marcus, now: Time.current).spent_cents
      bank_says("CHARGEBACK", "REQUIRES_RESPONSE")
      assert_includes Identity::CloseAccount.new(marcus.reload, now: Time.current).call[:outstanding][:items].pluck(:code), "my_disputes"
      assert_equal 0, Admin::Students::Page.new(marcus, now: Time.current).spent_cents
    end
  end
end
