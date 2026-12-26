require "test_helper"

module Packages
  # What the booking page says a package's renewals take from the card, and what the card then pays. Sat 12 Dec 2026,
  # 8:45 am: Lisa asks Daniel for 2-hour tennis lessons.
  class RenewalsTest < ActiveSupport::TestCase
    include ActiveJob::TestHelper

    def daniel = coach_profiles(:daniel)
    def lisa = users(:lisa)

    # What Lisa has: [hours, price, weeks it lasts, minutes left], and false when it doesn't renew.
    def has(*packages)
      travel_to t("2026-12-12 08:45")
      give_card(lisa)
      CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
      packages.each do |hours, price, weeks, left, renews = true|
        package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: hours, price_cents: price, expiry_weeks: weeks)
        Buy.new(PackageLink.create!(coach_profile: daniel, package: package), lisa, now: Time.current, auto_renew: renews).call
        package.package_purchases.sole.credit_batch.update!(minutes: left)
      end
    end

    def book(*starts, repeat: false)
      Requests::Book.new(lisa, daniel, times: starts.map { t(_1) }, length: 120, repeat: repeat, now: Time.current)
    end

    def said(asked) = Student::BookingPage.new(daniel, lisa, now: Time.current).renewal_line(asked)
    def paid = PackagePurchase.where(payer: lisa).where.not(renewed_from: nil).pluck(:price_cents).sort

    def accept(record)
      service = record.is_a?(RecurringSeries) ? Requests::AcceptSeries : Requests::AcceptBooking
      perform_enqueued_jobs(only: RenewPackageJob) { service.new(daniel, record.reload, now: Time.current).call }
    end

    # Daniel accepts then, and the daily job makes the later weeks up to the first lesson.
    def accept_weekly(first, at:, lessons: 4)
      series = book(first, repeat: true).call.series.sole
      travel_to t(at)
      accept(series)
      while Time.current < t(first) - 1.day
        travel_to Time.current + 1.day
        perform_enqueued_jobs(only: RenewPackageJob) { Series::Extend.new(series.reload, now: Time.current).call }
      end
      assert_equal lessons, series.lessons.count
    end

    [ "2026-12-12 09:00", "2026-12-20 09:00", "2027-01-06 05:00" ].each do |at|
      test "one package: how often it renews is known, and accepting on #{at} pays that" do
        with_payments do
          has([ 2, 16_000, 52, 60 ])
          assert_equal "Your package renews each time its credit is used up. Booking the first 4 weekly lessons renews it 4 times: " \
                       "4 x S$160 is then taken from your card.", said(book("2027-01-06 07:00", repeat: true))
          accept_weekly("2027-01-06 07:00", at: at)
          assert_equal [ 16_000 ] * 4, paid
        end
      end
    end

    # The renewed package lasts 4 weeks, so a week's lesson made later takes it before the 10 hours; lessons made at
    # once take the 10 hours.
    { "2026-12-12 09:00" => 4, "2026-12-20 09:00" => 3, "2027-01-06 05:00" => 1 }.each do |at, times|
      test "a 4-week package beside longer credit: the page says the most, and accepting on #{at} pays #{times} of it" do
        with_payments do
          has([ 2, 16_000, 4, 60 ], [ 10, 72_000, 52, 600, false ])
          assert_equal "A package renews each time its credit is used up. For the first 4 weekly lessons, that takes at most S$640 from your card.",
                       said(book("2027-01-06 07:00", repeat: true))
          accept_weekly("2027-01-06 07:00", at: at)
          assert_equal [ 16_000 ] * times, paid
        end
      end
    end

    # All four lessons are made the moment Daniel accepts, whichever day that is, so they take the longer credit first.
    [ "2026-12-12 09:00", "2026-12-15 09:00" ].each do |at|
      test "a 4-week package beside longer credit, the first lesson within days: accepting on #{at} pays the one renewal said" do
        with_payments do
          has([ 2, 16_000, 4, 60 ], [ 10, 72_000, 52, 600, false ])
          assert_equal "Your package renews each time its credit is used up: S$160 is then taken from your card.", said(book("2026-12-16 07:00", repeat: true))
          accept_weekly("2026-12-16 07:00", at: at)
          assert_equal [ 16_000 ], paid
        end
      end

      test "longer credit for only some of the first lessons: accepting on #{at} pays the two renewals said" do
        with_payments do
          has([ 3, 26_000, 4, 60 ], [ 4, 36_000, 52, 240, false ])
          assert_equal "Your package renews each time its credit is used up. Booking the first 4 weekly lessons renews it twice: " \
                       "2 x S$260 is then taken from your card.", said(book("2026-12-16 07:00", repeat: true))
          accept_weekly("2026-12-16 07:00", at: at)
          assert_equal [ 26_000 ] * 2, paid
        end
      end
    end

    # One request, from the first date, so Daniel can't accept the later one alone and renew it once more.
    test "one weekly time asked for from two dates: the page says what one request takes, before and after Repeat every week" do
      with_payments do
        has([ 2, 16_000, 4, 60 ], [ 10, 72_000, 52, 600, false ])
        asked = book("2026-12-16 07:00", "2026-12-23 07:00", repeat: true)
        line = "Your package renews each time its credit is used up: S$160 is then taken from your card."
        assert_equal line, said(asked)
        assert_equal line, Student::BookingPage.new(daniel, lisa, now: Time.current).weekly_renewal_line(book("2026-12-16 07:00", "2026-12-23 07:00")),
                     "the app's question, before a yes"
        series = asked.call.series.sole
        accept(series)
        assert_equal [ "2026-12-16", "2026-12-23", "2026-12-30", "2027-01-06" ], series.lessons.order(:starts_at).map { _1.starts_at.to_date.to_s }
        assert_equal [ 16_000 ], paid
      end
    end

    test "two packages that renew: the page says the most, and the card never pays more" do
      with_payments do
        has([ 2, 16_000, 52, 60 ], [ 2, 20_000, 52, 120 ])
        assert_equal "A package renews each time its credit is used up. For the first 4 weekly lessons, that takes at most S$760 from your card.",
                     said(book("2026-12-16 07:00", repeat: true))
        accept_weekly("2026-12-16 07:00", at: "2026-12-12 09:00")
        assert_operator paid.sum, :<=, 76_000
        assert_operator paid.sum, :>, 16_000 * 2
      end
    end

    test "lessons that aren't weekly: a renewal's credit goes to the others asked for, so a small package renews again" do
      with_payments do
        has([ 2, 16_000, 52, 60 ])
        asked = book("2026-12-14 07:00", "2026-12-16 07:00")
        assert_includes said(asked), "so it renews twice once Daniel accepts: 2 x S$160 is then taken from your card."
        asked.call.lessons.each { accept(_1) }
        assert_equal [ 16_000 ] * 2, paid
      end
    end

    test "lessons that aren't weekly take the longer credit as they are asked for, so the 4-week package renews once" do
      with_payments do
        has([ 2, 16_000, 4, 60 ], [ 10, 72_000, 52, 600, false ])
        asked = book("2026-12-14 07:00", "2026-12-16 07:00")
        assert_includes said(asked), "so it renews once Daniel accepts: S$160 is then taken from your card."
        asked.call.lessons.each { accept(_1) }
        assert_equal [ 16_000 ], paid
      end
    end

    test "two packages used up by lessons that aren't weekly: each renews, and which one renews again isn't known" do
      with_payments do
        has([ 2, 16_000, 52, 60 ], [ 2, 20_000, 52, 60 ])
        assert_includes said(book("2026-12-14 07:00")), "so they renew once Daniel accepts: S$360 in all is then taken from your card."
        asked = book("2026-12-14 07:00", "2026-12-16 07:00")
        assert_includes said(asked), "so they renew once Daniel accepts: at most S$560 in all is then taken from your card."
        asked.call.lessons.each { accept(_1) }
        assert_includes [ [ 16_000, 16_000, 20_000 ], [ 16_000, 20_000, 20_000 ] ], paid
      end
    end

    test "credit that runs out before the weekly lessons are made may not help, so the page says the most" do
      with_payments do
        has([ 2, 16_000, 52, 60 ], [ 10, 72_000, 52, 600, false ])
        CreditBatch.find_by!(payer: lisa, minutes: 600).update!(expires_on: "2027-01-01")
        assert_equal "A package renews each time its credit is used up. For the first 4 weekly lessons, that takes at most S$640 from your card.",
                     said(book("2027-01-06 07:00", repeat: true))
      end
    end

    # What `minutes` of lessons take, all of their credit taken by Wed 6 Jan.
    def renewals(minutes) = Renewals.new(Credits.open_batches(payer_id: lisa.id, coach_profile_id: daniel.id, sport_id: sports(:tennis).id, now: Time.current),
                                         minutes, now: Time.current, taken_until: Date.new(2027, 1, 6))

    test "a package that may run out before the lessons take it: its renewal isn't sure; on its last day it still is" do
      with_payments do
        has([ 2, 16_000, 52, 60 ])
        batch = CreditBatch.find_by!(payer: lisa)
        { "2027-01-05" => false, "2027-01-06" => true }.each do |last_day, known|
          batch.update!(expires_on: last_day)
          assert_equal [ [ 16_000 ], 16_000, known ], renewals(60).then { [ _1.each_cents, _1.most_cents, _1.known? ] }, last_day
        end
      end
    end

    test "a package bought again goes before other credit only when it runs out sooner, not on the same day" do
      with_payments do
        has([ 2, 16_000, 4, 60 ], [ 10, 72_000, 52, 600, false ])
        longer = CreditBatch.find_by!(payer: lisa, minutes: 600)
        longer.update!(added_at: 1.minute.from_now)
        { "2027-01-09" => 16_000, "2027-01-10" => 32_000 }.each do |last_day, most|
          longer.update!(expires_on: last_day)
          assert_equal most, renewals(240).most_cents, last_day
        end
      end
    end

    test "two packages renew and the lessons use up only the first: one renewal is said" do
      with_payments do
        has([ 2, 16_000, 26, 60 ], [ 10, 72_000, 52, 600 ])
        assert_equal [ [ 16_000 ], false ], renewals(60).then { [ _1.each_cents, _1.several? ] }
        assert_equal [ [ 16_000, 72_000 ], true ], renewals(660).then { [ _1.each_cents, _1.several? ] }
      end
    end

    test "with payments off nothing is said to be taken from the card" do
      has([ 2, 16_000, 52, 60 ])
      assert_equal [ [], 0 ], renewals(120).then { [ _1.each_cents, _1.most_cents ] }
    end

    # Anything goes: one to three packages, a weekly lesson up to four weeks away, and the coach accepts on any day
    # before it. What the page says is never less than the card then pays, and exact when it doesn't say "at most".
    10.times do |seed|
      test "any packages, any day accepted: what is said is what is paid, or the most it can be (#{seed})" do
        random = Random.new(seed)
        with_payments do
          packages = Array.new(random.rand(1..3)) do |index|
            hours = [ 2, 3, 4, 10 ].sample(random: random)
            price = 10_000 + (index * 1_000) + (hours * 7_000)
            [ hours, price, [ 4, 5, 8, 52 ].sample(random: random), random.rand(1..(hours * 2)) * 30, random.rand < 0.75 ]
          end
          has(*packages)
          # A Monday or a Wednesday, when Daniel teaches at 7 am.
          first = "#{Date.new(2026, 12, 14) + (random.rand(4) * 7) + [ 0, 2 ].sample(random: random)} 07:00"
          accepted = t(first) - random.rand(1..(t(first).to_date - Date.current).to_i).days + 2.hours
          lessons, renewals = book(first, repeat: true).first_weeks_renewals
          accept_weekly(first, at: accepted.strftime("%Y-%m-%d %H:%M"), lessons: lessons)

          about = "#{packages} first #{first}: said #{renewals.each_cents} most #{renewals.most_cents}, paid #{paid}"
          assert_operator paid.sum, :<=, renewals.most_cents, about
          assert_equal renewals.each_cents.sort, paid, about if renewals.known?
        end
      end
    end
  end
end
