require "test_helper"

# Automatic renewal turned off by staff (RenewalSwitch; spec, "Automatic renewal on and off", M263). Sarah Koh buys
# Daniel's 10 hours of tennis for S$955 with their saved card, with "Renew automatically" ticked, and books lessons with it.
module Packages
  class RenewalsOffTest < ActiveSupport::TestCase
    include ActiveJob::TestHelper

    def now = t("2026-12-12 08:45")
    def daniel = coach_profiles(:daniel)
    def sarah = users(:sarah_koh)

    setup do
      travel_to now
      @package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500)
      @day = t("2026-12-14 09:00")
    end

    def turn_off = RenewalSwitch.standing.update_all(ended_at: Time.current)

    def turn_on
      staff = User.create!(email: "sam@hicoach.app", name: "Sam", roles: [], password: "correct-horse")
      StaffMember.stub(:approves_payouts?, true) { Admin::RenewalSwitches.turn_on!(staff: staff, reason: "Email of 4 Jan", now: Time.current) }
    end

    def buy(fake, auto_renew: true)
      give_card(sarah) unless PaymentCard.active.exists?(user: sarah)
      purchase = Buy.new(PackageLink.create!(coach_profile: daniel, package: @package), sarah, now: now, auto_renew: auto_renew, **yes_another(@package, sarah)).call
      fake.captured.clear
      purchase
    end

    def book(*hours)
      hours.each do |h|
        perform_enqueued_jobs(only: RenewPackageJob) { create_confirmed(learner: :sarah_koh, starts_at: @day, ends_at: @day + h.hours) }
        @day += 1.day
      end
    end

    def notices = Notification.where(user: sarah).where("kind LIKE 'package_renew%'").order(:created_at)
    def bodies = notices.map { Push::Words.new(_1).message.body }

    test "a package bought with the box ticked doesn't renew while it is off: Sarah is told once what is left and where to buy it again" do
      with_payments do |fake|
        purchase = buy(fake)
        turn_off
        book(3, 3, 3)
        said = "You have 1 h of credit left to book from your 10 hours of tennis with Daniel. It doesn't renew automatically. " \
               "You can buy it again in Daniel's packages."
        assert_equal [ said ], bodies
        assert_equal "/my/coaches/daniel-reyes/packages", Push::Words.new(notices.sole).message.address

        book(1)
        2.times { PackageCreditsJob.perform_now }
        assert_equal [ said ], bodies
        assert_empty fake.captured
        assert_equal [ nil, nil, false ], [ purchase.reload.renewal, purchase.renewed_at, purchase.auto_renew ]
      end
    end

    test "one told that it renews, and used up once it was turned off, is told that it doesn't after all" do
      with_payments do |fake|
        buy(fake)
        book(3, 3, 3)
        turn_off
        book(1)
        assert_equal [ "Your 10 hours of tennis with Daniel renews automatically for S$955 when its last hour is booked.",
                       "All the credit of your 10 hours of tennis with Daniel is booked or used. It doesn't renew automatically. " \
                       "You can buy it again in Daniel's packages." ], bodies
        assert_empty fake.captured
      end
    end

    test "turned on again, one used up meanwhile isn't charged for, also when its job was missed" do
      with_payments do |fake|
        purchase = buy(fake)
        turn_off
        10.times { create_confirmed(learner: :sarah_koh, starts_at: @day += 1.day, ends_at: @day + 1.hour) }
        assert purchase.reload.auto_renew, "its job was missed"
        turn_on
        PackageCreditsJob.perform_now
        assert_empty fake.captured
        assert_not purchase.reload.auto_renew
      end
    end

    test "turned on again, one bought with the box ticked that has credit left renews as it was to" do
      with_payments do |fake|
        purchase = buy(fake)
        turn_off
        book(3, 3)
        PackageCreditsJob.perform_now
        assert_empty notices
        turn_on
        book(3, 1)
        assert_equal "paid", purchase.reload.renewal.status
        assert_equal [ 95_500 ], fake.captured.map(&:last)
      end
    end

    test "one bought while it is off never renews, whatever the app sent, also once it is on; its buyer is told with an hour left" do
      with_payments do |fake|
        turn_off
        purchase = buy(fake, auto_renew: true)
        assert_not purchase.auto_renew
        book(3, 3, 3)
        assert_match "You have 1 h of credit left", bodies.sole

        RenewalSwitch.create!(reason: "Agreed", started_at: now)
        book(1)
        PackageCreditsJob.perform_now
        assert_empty fake.captured
        assert_equal 1, notices.count
      end
    end

    test "nothing says that it renews, and it can't be turned on" do
      with_payments do |fake|
        purchase = buy(fake)
        assert Renew.new(purchase, now: now).price_when_used_up_cents
        turn_off
        renew = Renew.new(purchase, now: now)
        assert_equal [ nil, nil, nil ], [ renew.price_when_used_up_cents, renew.price_soon_cents, renew.last_hour_line ]
        assert_not Renew.under_way?(@package, sarah, now: now)
        assert_empty Student::Home.new(sarah, now: now).renewals(daniel)
        assert_not_includes Student::CloseAccount.new(sarah, now: now).does, "Your packages stop renewing by themselves."

        AutoRenew.off(purchase)
        refused = assert_raises(Requests::Refused) { AutoRenew.on(purchase.reload, sarah, now: now, shown_cents: nil) }
        assert_equal [ "package_renew_closed", "Packages don't renew automatically at the moment, so nothing was changed." ], [ refused.code, refused.message ]
        assert_not purchase.reload.auto_renew
      end
    end

    test "a renewal the server died in once the card was held lets the hold go when it was turned off since" do
      with_payments do |fake|
        purchase = buy(fake)
        10.times { create_confirmed(learner: :sarah_koh, starts_at: @day += 1.day, ends_at: @day + 1.hour) }
        fake.define_singleton_method(:confirm_hold) { |*args, **options| super(*args, **options); raise Interrupt }
        assert_raises(Interrupt) { Renew.new(purchase, now: Time.current).call }
        fake.singleton_class.remove_method(:confirm_hold)
        turn_off
        2.times do
          travel 1.hour
          PackageCreditsJob.perform_now
        end
        assert_equal "failed", purchase.reload.renewal.status
        assert_empty fake.captured
        assert_includes fake.released, purchase.renewal.intent_id
        assert_match "nothing was charged", bodies.last
      end
    end
  end
end
