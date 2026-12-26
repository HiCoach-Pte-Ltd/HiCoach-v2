require "test_helper"

module Student
  # Home, its lesson lists and Your packages read every coach, credit, review and package at once: a family with
  # many coaches asks the database no more than one with a single coach. Sat 12 Dec 2026, 8:45 am.
  class HomeQueriesTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")

    setup do
      travel_to now
      @user = User.create!(email: "many.coaches@example.sg", name: "Mina Tan", roles: [ "student" ])
      @learner = Learner.create!(user: @user, name: @user.name, birth_year: 1990)
      give_card(@user)
    end

    # The nth coach of theirs, who taught them once.
    def coach(n)
      person = User.create!(email: "their.coach#{n}@example.sg", name: "Coach #{('A'..'Z').to_a[n]}", roles: [ "coach" ])
      CoachProfile.create!(user: person, slug: "their-coach-#{n}").tap { lesson(_1, now - n.days, status: "completed") }
    end

    def lesson(coach, starts_at, **attributes)
      Lesson.create!({ coach_profile: coach, sport: sports(:tennis), learner: @learner, payer: @user, starts_at: starts_at, ends_at: starts_at + 1.hour,
                       status: "confirmed", created_via: "student_booking", rate_cents: 8000, cancellation_window_hours: 24 }.merge(attributes))
    end

    # A package of theirs with this coach, with an hour of its credit left.
    def package(coach, **attributes)
      package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 75_000)
      PackagePurchase.create!({ package: package, coach_profile: coach, sport: package.sport, payer: @user, hours: 10, price_cents: 75_000,
                                expiry_weeks: 52, payout: "per_lesson", status: "paid", paid_at: now - 3.days, charged_cents: 75_000 }.merge(attributes))
                     .tap { give_credit(@user, 60, coach_profile: coach, package_purchase: _1) }
    end

    # Every query counts, also one asked before: a page must not rely on its request to remember them.
    def queries(&block)
      count = 0
      counter = ->(*, payload) { count += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name]) }
      ActiveRecord::Base.uncached { ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block) }
      count
    end

    # How many more queries each screen asks for five of what the block makes than for two.
    def growth(screens, &make)
      (1..2).each(&make)
      screens.each_value(&:call) # what is read once for the process is read here
      two = screens.transform_values { queries(&_1) }
      (3..5).each(&make)
      screens.to_h { |name, screen| [ name, queries(&screen) - two[name] ] }
    end

    def web_home = -> { Home.new(@user, now: now).then { |home| [ home.empty?, home.coaches, home.waiting_for_you ] } }
    def app_home = -> { App::Home.new(@user, now: now).call }
    def packages = -> { App::PackagesScreen.new(@user, now: now).call }
    def coming_up = -> { App::ComingUp.new(@user, now: now).call }

    test "more coaches, each with credit, a lesson coming up and a review, ask for no more" do
      pickleball = Sport.create!(name: "Pickleball")
      grown = growth({ web: web_home, app: app_home, packages: packages, lessons: coming_up }) do |n|
        theirs = coach(n)
        give_credit(@user, 90, coach_profile: theirs, source: "refund")
        give_credit(@user, 60, coach_profile: theirs, source: "refund", sport: pickleball)
        lesson(theirs, now + n.days)
        Review.create!(coach_profile: theirs, author: @user, stars: 5) if n.even?
      end
      assert_equal({ web: 0, app: 0, packages: 0, lessons: 0 }, grown)

      cards = App::Home.new(@user, now: now).call[:coaches]
      assert_equal [ "Rate Coach B", "Change your review", "Rate Coach D", "Change your review", "Rate Coach F" ], cards.map { _1[:review][:label] }
      assert_equal [ [ "1 h of pickleball credit until 1 Jan 2030", "30 min of tennis credit until 1 Jan 2030", "Another 1 h is kept for your coming lessons." ] ] * 5, cards.map { _1[:credit_lines] }
    end

    test "lesson links they answered long ago are not read again" do
      theirs = coach(0)
      grown = growth({ web: web_home, lessons: coming_up }) do |n|
        series = RecurringSeries.create!(coach_profile: theirs, sport: sports(:tennis), learner: @learner, payer: @user, weekday: 3, start_minute: 600 + n,
                                         duration_minutes: 60, status: "ended", starts_on: Date.new(2026, 9, 2), rate_cents: 8000)
        LessonLink.create!(coach_profile: theirs, recurring_series: series, claimed_by: @user, claimed_at: now - 90.days)
      end
      assert_equal({ web: 0, lessons: 0 }, grown)
    end

    test "packages that didn't renew are looked up together, each with its own link" do
      grown = growth({ web: web_home }) do |n|
        theirs = coach(n)
        bought = package(theirs, renewed_at: now - 1.day)
        link = PackageLink.create!(coach_profile: theirs, package: bought.package, payer: @user)
        Notification.create!(user: @user, kind: "package_renewal_stopped", created_at: now - 1.day,
                             data: { purchase_id: bought.id, coach_name: theirs.user.name, hours: 10, sport_name: "Tennis", reason: "no_card",
                                     price_cents: 75_000, link_url: link.url })
      end
      assert_equal 3, grown[:web] # the fee in force, for whether each package is still on sale
      paths = Home.new(@user, now: now).coaches.map { |card| card.not_renewed.sole.path }
      assert_equal PackageLink.where(payer: @user).sort_by { _1.coach_profile.user.name }.map { "/p/#{_1.display_code}" }, paths
    end

    # What a renewal is decided by is asked for each package, as before a card is charged (Packages::Renew): 10 queries,
    # and one more in its last hour, for the weekly lessons that could book it.
    # A request answers all but one from memory: the fee in force (3 times), a stop on booking, the card and
    # whether renewals are on (RenewalSwitch; twice each).
    # The one is whether the account is shut, read from the database every time on purpose
    # (Identity::Access.refused_now?). Home's link to the page needs only the fee and the switch.
    test "more packages that renew ask only what each renewal is decided by" do
      with_payments do
        grown = growth({ app: app_home, packages: packages }) { |n| package(coach(n), auto_renew: true) }
        assert_equal({ app: 3 * 2, packages: 3 * 11 }, grown)
      end
      lines = App::PackagesScreen.new(@user, now: now).call[:coaches].flat_map { _1[:packages] }.map { _1[:line] }
      assert_equal [ "Your 10 hours of tennis renews automatically." ] * 5, lines
    end
  end
end
