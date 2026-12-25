require "test_helper"

# Unused credit is given up when its payer closes their account: nobody can book with it, and it runs out on its own last
# day (spec, "A student or parent who leaves", point 2). Sarah Koh bought 3 hours of tennis from Daniel for S$240 on Tue 1 Dec 2026, and has nothing booked.
module Student
  class CloseAccountCreditTest < ActiveJob::TestCase
    include ActionMailer::TestHelper

    def now = t("2026-12-12 08:45")
    def sarah = users(:sarah_koh)
    def daniel = coach_profiles(:daniel)
    def mei = coach_profiles(:mei)
    def tennis = sports(:tennis)

    setup { travel_to now }

    def buy(payout: "per_lesson", coach: daniel, payer: sarah, **more)
      package = Package.create!(coach_profile: coach, sport: tennis, hours: 3, price_cents: 24_000, payout: payout)
      purchase = PackagePurchase.create!(package: package, coach_profile: coach, sport: tennis, payer: payer, hours: 3, price_cents: 24_000,
                                         expiry_weeks: 52, payout: payout, **more)
      Packages::Buy.grant(purchase, charged_cents: 24_000, now: t("2026-12-01 10:00"))
      purchase.reload
    end

    def closing(user = sarah, **more) = Identity::CloseAccount.new(User.find(user.id), now: Time.current, ends_credit: true, **more)
    def after_last_day(purchase) = travel_to((purchase.credit_batch.expires_on + 1).in_time_zone + 1.hour)
    def screen(user = sarah) = closing(user).call
    def close(user = sarah, seen: screen(user).dig(:confirm, :credit)) = closing(user).close!("CLOSE", credit: seen)
    def lines = screen.dig(:credit, :lines)
    def expired(purchase) = CoachEarning.where(package_purchase: purchase, source: "package_credit_expired").pluck(:amount_cents)

    test "the coach of a Paid per lesson package gets what HiCoach still holds for it after its last day, once, as from anybody" do
      purchase = buy
      last_day = purchase.credit_batch.expires_on
      create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-08 10:00"), ends_at: t("2026-12-08 11:00")).update!(status: "completed")
      assert_equal 120, purchase.credit_batch.reload.left_minutes
      assert_equal [ "You lose 2 h of tennis credit with Daniel Reyes. Nothing is paid back." ], lines

      told = Notification.where(user: daniel.user).ids
      assert_no_difference([ -> { CardRefund.count }, -> { CoachEarning.count } ]) { close }
      # Of her weekly request, which closes. Of the credit a coach is told nothing.
      assert_equal %w[lesson_cancelled_account_off], Notification.where(user: daniel.user).where.not(id: told).pluck(:kind)
      batch = purchase.credit_batch.reload
      assert_equal [ now, last_day, 120 ], [ batch.given_up_at, batch.expires_on, batch.left_minutes ]
      assert_equal [ "1 h used by lessons", "2 h given up when they closed their account, not used" ], Admin::Students.gone_to(batch, Date.current)

      heard = Notification.where(user: sarah).count
      [ last_day.in_time_zone - 10.days + 11.hours, last_day.in_time_zone + 11.hours ].each do |at|
        travel_to at
        assert_no_error_reported { PackageCreditsJob.perform_now }
      end
      assert_empty expired(purchase)
      after_last_day(purchase)
      2.times { PackageCreditsJob.perform_now }
      assert_equal [ purchase.coach_cents - purchase.hour_cents ], expired(purchase)
      assert_equal [ true, purchase.coach_cents ], purchase.reload.then { [ _1.settled?, _1.paid_out_cents ] }
      assert_equal heard, Notification.where(user: sarah).count, "a closed account is told nothing"
    end

    test "the email that it is closed names the credit that ended" do
      buy
      buy(coach: mei)
      line = "Your unused credit ended with it: 3 h of tennis credit with Daniel Reyes and 3 h of tennis credit with Mei Tan. Nothing is paid back."
      sent = capture_emails { close; perform_enqueued_jobs }.find { _1.subject == "Your HiCoach account was closed" }
      [ sent.text_part, sent.html_part ].each do |part|
        assert_includes CGI.unescapeHTML(ActionController::Base.helpers.strip_tags(part.body.to_s)).squish, "Singapore time. #{line} If you closed it, there is nothing to do."
      end
    end

    test "nobody can book with it, no coach reads it, staff aren't asked to settle it and can't extend it" do
      purchase = buy
      close
      assert_equal 0, Credits.balance(payer_id: sarah.id, coach_profile_id: daniel.id, sport_id: tennis.id, now: Time.current).minutes
      assert_empty CloseAccount.for_staff(now: Time.current)
      assert_empty Admin::Students.with_credit(Date.current).where(payer: sarah)
      refused = assert_raises(Admin::Refused) do
        Admin::ExtendCredit.new(purchase.credit_batch, to: purchase.credit_batch.expires_on + 30, reason: "Back", by: StaffMember.new, now: Time.current).call
      end
      assert_equal "It was given up when the account was closed, so it can't be extended.", refused.message
    end

    test "it doesn't stop its coach from closing, and a closed coach is still paid for it on its last day" do
      purchase = buy.tap { _1.update!(intent_id: "int_paid") }
      credit = -> { Coach::CloseAccount.new(daniel, now: Time.current).outstanding.map(&:code).include?("credit") }
      assert credit.call
      close
      assert_not credit.call
      daniel.user.update!(closed_at: Time.current)
      assert_empty Coach::CloseAccount.for_staff(now: Time.current)[:credit]
      # The coach's page offers no "Remove this coach", which would pay Sarah back: she isn't waiting for it. Marcus is.
      assert Admin::CoachRemovals.nobody_to_remove?(daniel.reload, now: Time.current)
      travel 1.minute
      late = buy(payer: users(:marcus)).tap { _1.update!(intent_id: "int_late") }
      assert_not Admin::CoachRemovals.nobody_to_remove?(daniel, now: Time.current)
      late.credit_batch.destroy!
      after_last_day(purchase)
      Packages::Earn.expired(now: Time.current)
      assert_equal [ purchase.coach_cents ], expired(purchase)
    end

    test "a coach HiCoach removes before its last day pays it back, as for everybody with unused hours" do
      purchase = buy.tap { _1.update!(intent_id: "int_paid") }
      close
      assert_equal [ [ sarah, 180, purchase.coach_cents ] ], Packages::PayBack.preview(daniel, now: Time.current).map { [ _1.payer, _1.minutes, _1.cents ] }
    end

    test "credit with no price that was given up isn't listed for staff who remove the coach" do
      give_credit(sarah, 60, source: "weather")
      assert_equal 1, Packages::PayBack.left_out(daniel, now: Time.current).size
      close
      assert_empty Packages::PayBack.left_out(daniel, now: Time.current)
    end

    test "a bank that takes the payment back finds the hours unused: the coach is never paid for them and nobody owes" do
      Payments.gateway = fake = Payments::Fake.new
      package = Package.create!(coach_profile: daniel, sport: tennis, hours: 10, price_cents: 95_500, payout: "per_lesson")
      run = Packages::Buy.new(PackageLink.create!(coach_profile: daniel, package: package), sarah, now: Time.current)
      intent_id = run.start[:intent_id]
      fake.approve(intent_id)
      purchase = run.finish(intent_id)
      close
      travel 3.days
      fake.dispute_becomes("dst_1", intent_id: intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 95_500)
      Payments::Chargeback.new("dst_1", now: Time.current).call
      assert_equal 0, purchase.credit_batch.reload.left_minutes
      after_last_day(purchase)
      Packages::Earn.expired(now: Time.current)
      assert_empty expired(purchase)
      assert_empty UnpaidCharge.owing.where(package_purchase: purchase)
    ensure
      Payments.gateway = nil
    end

    test "Paid upfront, and credit nobody paid for: nothing more moves" do
      buy(payout: "upfront")
      give_credit(sarah, 60, source: "weather")
      assert_equal [ "You lose 4 h of tennis credit with Daniel Reyes. Nothing is paid back." ], lines
      assert_no_difference -> { CoachEarning.count } do
        close
        travel_to t("2028-01-10 09:00")
        Packages::Earn.expired(now: Time.current)
      end
    end

    test "a package that renews by itself doesn't renew for the credit that ended" do
      give_card(sarah)
      purchase = buy(auto_renew: true)
      assert_no_difference -> { PackagePurchase.count } do
        close
        PackageCreditsJob.perform_now
      end
      assert_not purchase.reload.auto_renew
    end

    test "each coach and sport has its own line" do
      buy
      give_credit(sarah, 30, sport: Sport.create!(name: "Padel"), source: "waiver")
      give_credit(sarah, 60, coach_profile: mei, source: "waiver")
      assert_equal [ "30 min of padel credit with Daniel Reyes", "3 h of tennis credit with Daniel Reyes", "1 h of tennis credit with Mei Tan" ]
        .map { "You lose #{_1}. Nothing is paid back." }, lines
      assert_equal "Closing can't be undone, and you lose 4 h 30 min of credit.", screen.dig(:confirm, :line)
    end

    test "a coach who is only on holiday is not said to be unbookable" do
      buy
      CoachHoliday.create!(coach_profile: daniel, starts_on: Date.new(2026, 12, 12), ends_on: Date.new(2026, 12, 20), set_at: now)
      assert_equal [ "You lose 3 h of tennis credit with Daniel Reyes. Nothing is paid back." ], lines
    end

    test "with a coach whose account is off it says whom to ask first, and closing is the same, also for one of Apple's private addresses" do
      sarah.update!(email: "abc123@privaterelay.appleid.com")
      purchase = buy
      daniel.user.update!(switched_off_at: Time.current)
      assert_equal [ "You lose 3 h of tennis credit with Daniel Reyes. Nothing is paid back. Daniel can't be booked now. " \
                     "To ask about this credit, write to hello@hicoach.app before you close." ], lines
      close
      assert_empty CloseAccount.for_staff(now: Time.current)
      assert purchase.credit_batch.reload.given_up_at
    end

    test "everything else still stops the closing, and the credit is untouched" do
      purchase = buy
      seen = screen.dig(:confirm, :credit)
      create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"))
      assert_equal %w[my_lessons], screen.dig(:outstanding, :items).pluck(:code)
      assert_equal [ "You lose 2 h of tennis credit with Daniel Reyes. Nothing is paid back." ], lines
      assert_equal "close_outstanding", assert_raises(::Requests::Refused) { close(seen: seen) }.code
      assert_equal [ nil, 120 ], [ purchase.credit_batch.reload.given_up_at, purchase.credit_batch.left_minutes ]
    end

    test "credit kept for a request waits for the request" do
      buy
      create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"), status: "waiting_for_coach")
      item = screen.dig(:outstanding, :items).sole
      assert_equal [ "my_kept_credit", "Take the request back first. If you close after that, you lose the credit and nothing is paid back." ], item.values_at(:code, :where)
    end

    test "all or nothing: when the closing fails after the credit, the credit is still theirs" do
      purchase = buy
      seen = screen.dig(:confirm, :credit)
      Identity::Access.stub(:shut!, ->(*, **) { raise "the database went away" }) { assert_raises(RuntimeError) { close(seen: seen) } }
      assert_equal [ nil, nil ], [ sarah.reload.closed_at, purchase.credit_batch.reload.given_up_at ]
    end

    test "another parent's credit for the same child is theirs and stays" do
      tom = User.create!(email: "tom.lee@example.sg", name: "Tom Lee", roles: %w[student parent])
      child = Children.add(sarah, name: "Ella", birth_year: 2016, now: Time.current)
      GuardianLink.create!(parent: tom, learner: child)
      buy
      theirs = buy(payer: tom)
      close
      assert_equal [ nil, 180 ], [ theirs.credit_batch.reload.given_up_at, theirs.credit_batch.left_minutes ]
      assert_empty expired(theirs)
    end

    test "HiCoach closing an account nobody signs in to never ends credit" do
      buy
      assert_not Identity::CloseAccount.new(sarah, now: Time.current).clear?
    end
  end
end
