require "test_helper"

# Unused credit ends when its payer closes their account, as if its last day had come (spec, "A student or parent who
# leaves", point 2). Sarah Koh bought 3 hours of tennis from Daniel for S$240 on Tue 1 Dec 2026, and has nothing booked.
module Student
  class CloseAccountCreditTest < ActiveJob::TestCase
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
    def screen(user = sarah) = closing(user).call
    def close(user = sarah, seen: screen(user).dig(:confirm, :credit)) = closing(user).close!("CLOSE", credit: seen)
    def lines = screen.dig(:credit, :lines)
    def expired(purchase) = CoachEarning.where(package_purchase: purchase, source: "package_credit_expired").pluck(:amount_cents)

    test "the coach of a Paid per lesson package gets what HiCoach still holds for it, once, as for credit that ran out" do
      purchase = buy
      last_day = purchase.credit_batch.expires_on
      create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-08 10:00"), ends_at: t("2026-12-08 11:00")).update!(status: "completed")
      assert_equal 120, purchase.credit_batch.reload.left_minutes
      assert_equal [ "You lose 2 h of tennis credit with Daniel Reyes. Nothing is paid back." ], lines

      told = Notification.where(user: daniel.user).ids
      assert_no_difference(-> { CardRefund.count }) { close }
      # Of her weekly request, which closes. Of credit that ran out a coach is told nothing.
      assert_equal %w[lesson_cancelled_account_off], Notification.where(user: daniel.user).where.not(id: told).pluck(:kind)
      assert_equal [ purchase.coach_cents - purchase.hour_cents ], expired(purchase)
      assert purchase.reload.settled?
      assert_equal purchase.coach_cents, purchase.paid_out_cents
      assert_equal [ last_day, Date.new(2026, 12, 11) ], [ purchase.credit_batch.given_up_from, purchase.credit_batch.expires_on ]

      travel 1.day
      assert_no_error_reported { PackageCreditsJob.perform_now }
      assert_equal 1, expired(purchase).size
      assert_empty CloseAccount.for_staff(now: Time.current)
      assert_equal [ "1 h used by lessons", "2 h given up when they closed their account, not used" ],
                   Admin::Students.gone_to(purchase.credit_batch, Date.current)
      assert_raises(Admin::Refused) do
        Admin::ExtendCredit.new(purchase.credit_batch, to: Date.new(2027, 6, 1), reason: "Back", by: daniel.user, now: Time.current).call
      end
    end

    test "it pays the same as the same package running out" do
      gone, ran_out = buy, buy(payer: User.create!(email: "ann.goh@example.sg", name: "Ann Goh", roles: %w[student]))
      close
      ran_out.credit_batch.update!(expires_on: Date.new(2026, 12, 11))
      Packages::Earn.expired(now: Time.current)
      paid = [ gone, ran_out ].map do |purchase|
        CoachEarning.where(package_purchase: purchase).sole.then { [ _1.source, _1.amount_cents, _1.happened_at ] + purchase.reload.values_at(:paid_out_cents, :earned_minutes, :expired_minutes) }
      end
      assert_equal(*paid)
    end

    test "Paid upfront, and credit nobody paid for: nothing more moves" do
      buy(payout: "upfront")
      give_credit(sarah, 60, source: "weather")
      assert_equal [ "You lose 4 h of tennis credit with Daniel Reyes. Nothing is paid back." ], lines
      assert_no_difference(-> { CoachEarning.count }) { close }
      assert_empty CloseAccount.credit_left(Time.current)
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

    test "with a coach whose account is off, the credit stays on record for staff, and its money with HiCoach" do
      purchase = buy
      daniel.user.update!(switched_off_at: Time.current)
      assert_equal [ "You have 3 h of tennis credit with Daniel Reyes, who can't be booked now. HiCoach's staff look at it and write to you at #{sarah.email}." ], lines
      assert_equal "Closing can't be undone.", screen.dig(:confirm, :line)
      close
      assert_empty expired(purchase)
      assert_equal 180, purchase.credit_batch.reload.left_minutes
      assert_equal [ sarah ], CloseAccount.for_staff(now: Time.current).map(&:user)

      # Nobody settled it by its last day: it runs out like any other.
      Packages::Earn.expired(now: (purchase.credit_batch.expires_on + 1).in_time_zone)
      assert_equal [ purchase.coach_cents ], expired(purchase)
    end

    test "staff couldn't write to one of Apple's private addresses, so there that credit still stops the closing" do
      sarah.update!(email: "abc123@privaterelay.appleid.com")
      buy
      assert_nil screen[:outstanding], "with a coach who can be booked it ends like any other"
      daniel.user.update!(switched_off_at: Time.current)
      assert_equal %w[my_credit], screen.dig(:outstanding, :items).pluck(:code)
      assert_nil screen[:credit]
    end

    test "everything else still stops the closing, and the credit is untouched" do
      purchase = buy
      seen = screen.dig(:confirm, :credit)
      create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"))
      assert_equal %w[my_lessons], screen.dig(:outstanding, :items).pluck(:code)
      assert_equal [ "You lose 2 h of tennis credit with Daniel Reyes. Nothing is paid back." ], lines
      assert_equal "close_outstanding", assert_raises(::Requests::Refused) { close(seen: seen) }.code
      assert_equal [ nil, 120 ], [ purchase.credit_batch.reload.given_up_from, purchase.credit_batch.left_minutes ]
    end

    test "credit kept for a request waits for the request" do
      buy
      create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"), status: "waiting_for_coach")
      item = screen.dig(:outstanding, :items).sole
      assert_equal [ "my_kept_credit", "Take the request back first. If you close after that, you lose the credit and nothing is paid back." ], item.values_at(:code, :where)
    end

    test "all or nothing: when paying one coach fails, no credit ends and the account stays open" do
      first, second = buy, buy(coach: mei)
      seen = screen.dig(:confirm, :credit)
      expire = Packages::Earn.method(:expire)
      calls = 0
      failing = ->(batch, now:) { (calls += 1) == 2 ? raise("the database went away") : expire.call(batch, now: now) }
      Packages::Earn.stub(:expire, failing) { assert_raises(RuntimeError) { close(seen: seen) } }
      assert_equal 2, calls
      assert_nil sarah.reload.closed_at
      assert_equal [ [], [] ], [ expired(first), expired(second) ]
      assert_equal [ 180, 180 ], [ first, second ].map { _1.credit_batch.reload.then { |b| b.expires_on > Date.current ? b.left_minutes : 0 } }
    end

    test "another parent's credit for the same child is theirs and stays" do
      tom = User.create!(email: "tom.lee@example.sg", name: "Tom Lee", roles: %w[student parent])
      child = Children.add(sarah, name: "Ella", birth_year: 2016, now: Time.current)
      GuardianLink.create!(parent: tom, learner: child)
      buy
      theirs = buy(payer: tom)
      close
      assert_equal [ nil, 180 ], [ theirs.credit_batch.reload.given_up_from, theirs.credit_batch.left_minutes ]
      assert_empty expired(theirs)
    end

    test "HiCoach closing an account nobody signs in to never ends credit" do
      buy
      assert_not Identity::CloseAccount.new(sarah, now: Time.current).clear?
    end
  end
end
