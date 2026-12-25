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
      CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
      @package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500)
      @day = t("2026-12-14 09:00")
    end

    # A minute goes by at each switch: the clock stands still in these tests, and `notices` are read in the order of their times.
    def turn_off
      travel 1.minute
      RenewalSwitch.standing.update_all(ended_at: Time.current)
    end

    def turn_on
      travel 1.minute
      staff = User.create!(email: "sam@hicoach.app", name: "Sam", roles: [], password: "correct-horse")
      StaffMember.stub(:approves_payouts?, true) { Admin::RenewalSwitches.turn_on!(staff: staff, reason: "Email of 4 Jan", now: Time.current) }
    end

    def buy(fake, auto_renew: true)
      give_card(sarah) unless PaymentCard.active.exists?(user: sarah)
      purchase = Buy.new(PackageLink.create!(coach_profile: daniel, package: @package), sarah, now: Time.current, auto_renew: auto_renew, **yes_another(@package, sarah)).call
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

    test "Home on hicoach.app and Your packages say it too: until it is bought again or renewals are on" do
      with_payments do |fake|
        buy(fake)
        travel 1.minute
        said = -> { Student::Home.new(User.find(sarah.id), now: Time.current).coaches.find { _1.name == "Daniel Reyes" }.not_renewed.map { _1.to_h.values } }
        turn_off
        book(3, 3)
        assert_empty said.call
        book(3)
        line = "Your 10 hours of tennis doesn't renew automatically."
        again = [ "#{line} You can buy it again in Daniel's packages.", "See Daniel's packages", "/daniel-reyes/packages" ]
        assert_equal [ again ], said.call
        book(1)
        assert_equal [ again ], said.call
        screen = Student::App::PackagesScreen.new(sarah, now: Time.current).call
        assert_equal [ "No credit left to book with", [ again.first ] ], [ screen[:none_line], screen[:coaches].sole[:credit_lines].last(1) ]
        assert_equal "/my/coaches/daniel-reyes/packages", screen[:next].sole[:address]

        @package.update!(status: "paused")
        assert_equal [ [ line, nil, nil ] ], said.call
        @package.update!(status: "active")
        CoachSport.where(coach_profile: daniel).update_all(sport_id: Sport.find_or_create_by!(name: "Padel").id)
        assert_equal [ [ line, nil, nil ] ], said.call, "Daniel's packages don't list it"
        CoachSport.where(coach_profile: daniel).update_all(sport_id: sports(:tennis).id)
        Student::CardPage.stub(:owed_before_buying, "Pay first.") do
          Student::CardPage.stub(:on_home, { button: "See what's owed" }) do
            assert_equal [ [ "#{line} Pay first.", "See what's owed", "/account/card" ] ], said.call
          end
        end

        on = turn_on
        assert_empty said.call, "Home has the package's own line then, with Turn on"
        on.update!(ended_at: Time.current)
        travel 1.minute
        buy(fake, auto_renew: false)
        assert_empty said.call
      end
    end

    test "one bought without the box ticked isn't on Home: it was never to renew" do
      with_payments do |fake|
        buy(fake, auto_renew: false)
        turn_off
        book(3, 3, 3)
        assert_equal 1, notices.count
        assert_empty Student::Home.new(sarah, now: Time.current).coaches.flat_map(&:not_renewed)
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

    # The renewal's price is held on the card, and the server dies before it is taken. Staff then turn renewals off.
    def renewal_held_then_off(fake)
      purchase = buy(fake)
      10.times { create_confirmed(learner: :sarah_koh, starts_at: @day += 1.day, ends_at: @day + 1.hour) }
      fake.define_singleton_method(:confirm_hold) { |*args, **options| super(*args, **options); raise Interrupt }
      assert_raises(Interrupt) { Renew.new(purchase, now: Time.current).call }
      fake.singleton_class.remove_method(:confirm_hold)
      turn_off
      purchase.reload.renewal
    end

    test "Airwallex's own message about a renewal held before it was turned off takes nothing: the hold goes, and Sarah is told once" do
      with_payments do |fake|
        renewal = renewal_held_then_off(fake)
        Buy.settle(renewal, now: Time.current)
        assert_empty fake.captured
        assert_equal [ "failed", [ renewal.intent_id ] ], [ renewal.reload.status, fake.released ]
        2.times do
          travel 1.hour
          PackageCreditsJob.perform_now
        end
        assert_equal 1, bodies.count { _1.include?("nothing was charged") }
      end
    end

    test "turned off in the seconds while Sarah's card is asked: the hold goes, and nobody says that the card was declined" do
      with_payments do |fake|
        purchase = buy(fake)
        off = -> { turn_off }
        fake.define_singleton_method(:confirm_hold) { |*args, **options| super(*args, **options).tap { off.call } }
        book(5, 5)
        assert_empty fake.captured
        assert_equal [ purchase.reload.renewal.intent_id ], fake.released
        2.times do
          travel 1.hour
          PackageCreditsJob.perform_now
        end
        assert_equal [ "package_renewal_stopped" ], notices.pluck(:kind) - [ "package_renews_soon" ]
        assert_match "nothing was charged", bodies.last
        assert_not purchase.reload.auto_renew
      end
    end

    test "told that it doesn't renew, then turned on by its buyer: they are told the price before it is charged" do
      with_payments do |fake|
        purchase = buy(fake, auto_renew: false)
        turn_off
        book(3, 3, 3)
        assert_match "It doesn't renew automatically.", bodies.sole
        turn_on
        perform_enqueued_jobs(only: RenewPackageJob) { AutoRenew.on(purchase.reload, sarah, now: Time.current, shown_cents: nil) }
        assert_empty fake.captured
        assert_match "S$955", bodies.last
        assert_equal 2, bodies.size
      end
    end

    test "used up while it is off and their bank has the money: once it is on and the bank gives it back, nothing is charged" do
      with_payments do |fake|
        purchase = buy(fake)
        turn_off
        10.times { create_confirmed(learner: :sarah_koh, starts_at: @day += 1.day, ends_at: @day + 1.hour) }
        dispute = CardDispute.create!(package_purchase: purchase, airwallex_id: "dst_1", stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 95_500,
                                      opened_at: Time.current)
        assert dispute.money_taken?
        turn_on
        dispute.update!(status: "WON")
        assert_not dispute.money_taken?
        PackageCreditsJob.perform_now
        assert_empty fake.captured
        assert_equal [ false, nil ], [ purchase.reload.auto_renew, purchase.renewal ]
      end
    end

    test "a renewal the server died in once the card was held lets the hold go when it was turned off since" do
      with_payments do |fake|
        renewal = renewal_held_then_off(fake)
        2.times do
          travel 1.hour
          PackageCreditsJob.perform_now
        end
        assert_equal "failed", renewal.reload.status
        assert_empty fake.captured
        assert_includes fake.released, renewal.intent_id
        assert_match "nothing was charged", bodies.last
      end
    end
  end
end
