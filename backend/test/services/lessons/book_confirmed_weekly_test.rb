require "test_helper"

# A weekly lesson the coach books as confirmed (spec, "Lessons the coach confirms: weekly lessons too",
# Joshua, 11 Dec 2026): the credit pays while it lasts, then the saved card under the usual hold rules,
# and with no saved card each of those weeks goes out as a lesson link and the coach is told.
module Lessons
  class BookConfirmedWeeklyTest < ActiveSupport::TestCase
    include ActiveJob::TestHelper

    # Sat 12 Dec 2026, 8:45 am. Daniel is free on Wednesdays at 8:00 am: 16, 23 and 30 Dec and 6 Jan
    # are the four weeks made at once. S$80 an hour, a 24-hour cancellation window.
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)
    def lisa = users(:lisa)
    def chloe = learners(:chloe)
    def tennis = sports(:tennis)
    def tom = @tom ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: []).tap { GuardianLink.create!(parent: _1, learner: chloe) }

    setup do
      CoachSport.create!(coach_profile: coach, sport: tennis, hourly_rate_cents: 8000)
      CoachStudent.create!(coach_profile: coach, payer: lisa, learner: chloe, joined_on: Date.new(2026, 9, 1))
      # Lisa's Saturday lessons with Daniel are out of the way: only the weekly lesson booked here takes her credit.
      recurring_series(:chloe_saturdays).update_columns(status: "cancelled")
      Lesson.where(payer: lisa, status: "confirmed").update_all(status: "cancelled")
    end

    def params(**overrides)
      ActionController::Parameters.new({
        student: { learner_id: chloe.id, payer_id: lisa.id },
        starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: true,
        place_chosen_by: "coach", location_name: "Condo court, East Coast", court_booker: "student",
        title: "Chloe's serve", note_for_student: "Chloe brings her own racquet.", private_note: "Unit #12-04"
      }.merge(overrides))
    end

    def book(at: now, **overrides) = travel_to(at) { BookConfirmed.new(coach, params(**overrides), now: at).call }
    def offer(**overrides) = travel_to(now) { BookConfirmed.offer(coach, params(**overrides), now: now) }
    def refusal(**overrides) = assert_raises(::Requests::Refused) { book(**overrides) }

    def credit(minutes, payer: lisa)
      CreditBatch.create!(payer: payer, coach_profile: coach, sport: tennis, source: "package", minutes: minutes,
                          added_at: t("2026-12-01 10:00"), expires_on: Date.new(2030, 1, 1))
    end

    def left(payer = lisa) = Credits.balance(payer_id: payer.id, coach_profile_id: coach.id, sport_id: tennis.id, now: now).minutes
    def series = RecurringSeries.where.not(coach_confirmed_at: nil).sole
    def weeks = series.lessons.order(:starts_at).to_a
    def week(day) = series.lessons.find_by!(starts_at: t("#{day} 08:00"))
    def reserved = weeks.map { _1.reload.reserved_credit_minutes }
    # The jobs that run by the clock, at a time.
    def run_jobs(at, *jobs) = travel_to(t(at)) { jobs.each(&:perform_now) }
    def cancel(user, lesson, scope, at) = travel_to(t(at)) { CancelByStudent.new(user, lesson, scope: scope, now: t(at)).call }

    test "it starts at once: the weekly lesson runs, its four weeks are booked and no card is held" do
      credit(300)
      first = with_payments do |fake|
        book.tap { assert_empty fake.held }
      end

      assert_equal [ "active", now, 3, 480, 60, chloe, lisa ],
                   [ series.status, series.coach_confirmed_at, series.weekday, series.start_minute, series.duration_minutes, series.learner, series.payer ]
      assert_equal [ t("2026-12-16 08:00"), t("2026-12-23 08:00"), t("2026-12-30 08:00"), t("2027-01-06 08:00") ], weeks.map(&:starts_at)
      assert_equal first, weeks.first
      assert_equal [ [ "confirmed", "series", now + 24.hours, "Chloe's serve", "Chloe brings her own racquet.", "Unit #12-04" ] ],
                   weeks.map { [ _1.status, _1.created_via, _1.free_cancel_until, _1.title, _1.coach_note_for_student, _1.coach_private_note ] }.uniq
      assert_empty CardPayment.where(lesson: weeks)
      # It holds its weekly time from then on, as any weekly lesson.
      error = assert_raises(::Requests::Refused) { Requests::TimeCheck.refuse_unless_free!(coach, t("2027-03-03 08:00"), t("2027-03-03 09:00")) }
      assert_equal "held_by_series", error.code
    end

    test "weeks the credit covers reserve it once, the soonest first, however often the jobs run" do
      credit(150)
      book
      assert_equal [ 60, 60, 30, 0 ], reserved
      assert_equal 0, left

      with_payments do
        run_jobs("2026-12-12 09:00", ExtendSeriesJob, CardHoldsJob, ExtendSeriesJob, CardHoldsJob)
      end
      assert_equal [ 60, 60, 30, 0 ], reserved
      assert_equal 150, CreditUse.where(lesson: weeks, status: "reserved").sum(:minutes)
      assert_equal 4, weeks.size
    end

    test "the first week past the credit is held and charged on the card exactly as a booked weekly lesson's week" do
      credit(60)
      give_card(lisa)
      give_card(users(:marcus))
      book
      # Marcus's weekly lesson, booked the usual way, an hour later on the same days at the same rate.
      usual = RecurringSeries.create!(coach_profile: coach, sport: tennis, learner: learners(:marcus), payer: users(:marcus), weekday: 3,
                                      start_minute: 540, duration_minutes: 60, starts_on: Date.new(2026, 12, 16), status: "active",
                                      rate_cents: 8000, **coach.booked_settings)
      travel_to(now) { Series::Extend.new(usual, now: now).call }
      money = ->(lesson) { lesson.card_payments.reload.map { [ _1.status, _1.amount_cents, _1.charged_cents ] } }
      mine = week("2026-12-23")
      theirs = usual.lessons.find_by!(starts_at: t("2026-12-23 09:00"))

      with_payments do |fake|
        # The first week, paid with credit, ends with no card touched.
        run_jobs("2026-12-16 09:05", CardHoldsJob, CardChargesJob)
        assert_equal [ "completed", [ [ 60, "used" ] ], [] ], [ weeks.first.reload.status, weeks.first.credit_uses.pluck(:minutes, :status), money.call(weeks.first) ]

        # The second week: not before 6 days ahead, then held once.
        run_jobs("2026-12-17 07:55", CardHoldsJob)
        assert_empty money.call(mine)
        run_jobs("2026-12-17 09:05", CardHoldsJob, CardHoldsJob)
        assert_equal [ [ "held", 8000, nil ] ], money.call(mine)
        assert_equal money.call(theirs), money.call(mine)
        assert_includes fake.held.map(&:last), 8000

        run_jobs("2026-12-23 10:05", CardChargesJob, CardChargesJob)
        assert_equal [ [ "charged", 8000, 8000 ] ], money.call(mine)
        assert_equal money.call(theirs), money.call(mine)
        assert_equal [ "completed", "completed" ], [ mine.reload.status, theirs.reload.status ]
        assert_nil mine.unpaid_charge
        # The coach earns from it as from the other.
        assert_equal [ 1, CoachEarning.where(lesson: theirs).pluck(:amount_cents) ],
                     [ CoachEarning.where(lesson: mine).count, CoachEarning.where(lesson: mine).pluck(:amount_cents) ]
      end
    end

    test "a week the credit covers in part has the rest held on the card" do
      credit(90)
      give_card(lisa)
      book
      with_payments do |fake|
        run_jobs("2026-12-17 09:05", CardHoldsJob)
        assert_equal [ 4000 ], fake.held.map(&:last)
        run_jobs("2026-12-23 09:05", CardChargesJob)
        assert_equal [ 4000 ], fake.captured.map(&:last)
      end
      assert_equal [ [ 30, "used" ] ], week("2026-12-23").credit_uses.pluck(:minutes, :status)
    end

    test "with auto-renew on, the package renews when its last credit is reserved and the weekly lesson goes on with credit" do
      package = Package.create!(coach_profile: coach, sport: tennis, hours: 5, price_cents: 38_000)
      give_card(lisa)
      with_payments do |fake|
        travel_to(now) { Packages::Buy.new(PackageLink.create!(coach_profile: coach, package: package), lisa, now: now, auto_renew: true).call }
        fake.captured.clear

        perform_enqueued_jobs(only: RenewPackageJob) { book }
        assert_equal [ [ 60, 60, 60, 60 ], 60 ], [ reserved, left ]
        assert_empty fake.captured

        # Thu 17 Dec: the fifth week (Wed 13 Jan) is made and takes the last hour, so the package is bought again.
        perform_enqueued_jobs(only: RenewPackageJob) { run_jobs("2026-12-17 03:17", ExtendSeriesJob) }
        assert_equal [ 38_000 ], fake.captured.map(&:last)
        assert_equal [ [ 60, 60, 60, 60, 60 ], 300 ], [ reserved, left ]

        # The sixth week takes the new credit, and no lesson's card is ever held.
        perform_enqueued_jobs(only: RenewPackageJob) { run_jobs("2026-12-24 03:17", ExtendSeriesJob, CardHoldsJob) }
        assert_equal [ 60, 60, 60, 60, 60, 60 ], reserved
        assert_empty fake.held
        assert_empty CardPayment.where(lesson: weeks)
      end
    end

    test "a package that renews stays as it is through the coach's holiday, and renews at the week after it" do
      package = Package.create!(coach_profile: coach, sport: tennis, hours: 5, price_cents: 38_000)
      give_card(lisa)
      with_payments do |fake|
        travel_to(now) { Packages::Buy.new(PackageLink.create!(coach_profile: coach, package: package), lisa, now: now, auto_renew: true).call }
        fake.captured.clear
        perform_enqueued_jobs(only: RenewPackageJob) { book }
        # Away for two of the four weeks made, and for the fifth, which would have taken the last hour.
        away = { starts_on: Date.new(2026, 12, 30), ends_on: Date.new(2027, 1, 13) }
        travel_to(now) { Holidays::Set.new(coach, **away, now: now).call }
        assert_equal 180, left
        %w[2026-12-17 2026-12-24 2026-12-31].each do |day|
          perform_enqueued_jobs(only: RenewPackageJob) { run_jobs("#{day} 03:17", ExtendSeriesJob, PackageCreditsJob) }
          assert_empty fake.captured, day
        end
        assert_equal 60, left
        perform_enqueued_jobs(only: RenewPackageJob) { run_jobs("2027-01-07 03:17", ExtendSeriesJob) }
        assert_equal [ 38_000 ], fake.captured.map(&:last)
      end
    end

    test "when the package's renewal is declined, the next week goes to the saved card under the usual hold rules" do
      package = Package.create!(coach_profile: coach, sport: tennis, hours: 2, price_cents: 15_000)
      give_card(lisa)
      with_payments do |fake|
        travel_to(now) { Packages::Buy.new(PackageLink.create!(coach_profile: coach, package: package), lisa, now: now, auto_renew: true).call }
        fake.captured.clear
        fake.decline_with = "card_declined"
        perform_enqueued_jobs(only: RenewPackageJob) { book }
        assert_equal [ 60, 60, 0, 0 ], reserved
        assert_empty fake.captured
        assert Notification.exists?(user: lisa, kind: "package_renewal_declined")

        # The card works again by the time the third week's hold is due.
        fake.decline_with = nil
        run_jobs("2026-12-24 09:05", CardHoldsJob)
        assert_equal [ 8000 ], fake.held.map(&:last)

        # And when it doesn't, the week is cancelled as any lesson whose hold fails.
        fake.decline_with = "card_declined"
        run_jobs("2026-12-31 09:05", CardHoldsJob)
        fourth = week("2027-01-06")
        assert_equal [ "cancelled", "failed_hold" ], [ fourth.status, fourth.cancellation.reason ]
        assert_nil fourth.lesson_link
      end
    end

    test "with no saved card, a week past the credit goes out as a lesson link and the coach is told" do
      credit(60)
      book
      second = week("2026-12-23")
      with_payments do |fake|
        run_jobs("2026-12-17 07:55", CardHoldsJob)
        assert_equal "confirmed", second.reload.status

        run_jobs("2026-12-17 09:05", CardHoldsJob, CardHoldsJob)
        assert_empty fake.held
      end

      assert_equal [ "waiting_for_student", "active" ], [ second.reload.status, series.status ]
      link = LessonLink.find_by!(lesson: second)
      assert_equal [ coach, true, "coach", nil ], [ link.coach_profile, link.for_child, link.place_chosen_by, link.recurring_series ]
      assert_nil second.cancellation

      notice = Notification.where(kind: "week_sent_as_link").sole
      assert_equal [ coach.user, second, series, "coach" ], [ notice.user, notice.lesson, notice.recurring_series, notice.side ]
      message = Push::Words.new(notice).message
      assert_equal [ "Lesson sent as a lesson link",
                     "Lisa's credit doesn't cover Chloe's lesson on Wed 23 Dec, 8:00 am, and Lisa has no saved card. " \
                     "It was sent to Lisa as a lesson link to accept and pay.", "/lessons/#{second.id}" ],
                   [ message.title, message.body, message.address ]

      told = Notification.where(kind: "lesson_link_sent").sole
      assert_equal [ lisa, second, series, "student" ], [ told.user, told.lesson, told.recurring_series, told.side ]
      message = Push::Words.new(told).message
      assert_equal [ "Daniel sent you a lesson to accept",
                     "Your credit doesn't cover Chloe's lesson on Wed 23 Dec, 8:00 am, and you have no saved card. " \
                     "Accept it and pay to keep it.", link.url ], [ message.title, message.body, message.address ]

      # Lisa finds it under "Waiting for you" and is reminded of it, as of any lesson link.
      at = t("2026-12-17 09:06")
      assert_equal [ link ], Student::Agenda.new(lisa, now: at).open_links
      assert_equal [ [ "link", link, lisa.id ] ], Reminders::Waiting.new(now: at).things.select { _1.kind == "link" }.map { [ _1.kind, _1.record, _1.user_id ] }
      # The other weeks stand, and the first week's credit is untouched.
      assert_equal %w[confirmed waiting_for_student confirmed confirmed], weeks.map(&:status)
      assert_equal [ 60, 0, 0, 0 ], reserved
    end

    # The fact the change is safe because of (blast radius): only a weekly lesson the coach booked as
    # confirmed is ever turned into a link. Every other lesson meets the holds check as before.
    test "a weekly lesson booked the usual way, and one lesson the coach booked, are never sent as links: with no card the hold rules stand" do
      credit(60)
      marcus = users(:marcus)
      marcus.update!(airwallex_customer_id: "cus_marcus")
      usual = RecurringSeries.create!(coach_profile: coach, sport: tennis, learner: learners(:marcus), payer: marcus, weekday: 3,
                                      start_minute: 540, duration_minutes: 60, starts_on: Date.new(2026, 12, 16), status: "active",
                                      rate_cents: 8000, **coach.booked_settings)
      travel_to(now) { Series::Extend.new(usual, now: now).call }
      theirs = usual.lessons.find_by!(starts_at: t("2026-12-23 09:00"))
      one_off = book(repeats: false)
      assert_not Series::WeekAsLink.for?(theirs)
      assert_not Series::WeekAsLink.for?(one_off)
      assert_nil travel_to(t("2026-12-17 10:05")) { Series::WeekAsLink.new(theirs, now: Time.current).call }

      with_payments do
        run_jobs("2026-12-17 10:05", CardHoldsJob)
        assert_equal "confirmed", theirs.reload.status
        # 24 hours before it, still with no hold: cancelled as a failed hold, as before.
        run_jobs("2026-12-22 09:05", CardHoldsJob)
      end
      assert_equal [ "cancelled", "failed_hold" ], [ theirs.reload.status, theirs.cancellation.reason ]
      assert_equal [ 0, 0 ], [ LessonLink.count, Notification.where(kind: "week_sent_as_link").count ]
      assert_equal "confirmed", one_off.reload.status
    end

    test "someone with a card on file that is no longer active gets the link too, and nothing is sent while payments are off" do
      credit(60)
      give_card(lisa).update!(status: "disabled")
      book
      run_jobs("2026-12-17 09:05", CardHoldsJob)
      assert_equal "confirmed", week("2026-12-23").status

      with_payments { run_jobs("2026-12-17 09:05", CardHoldsJob) }
      assert_equal "waiting_for_student", week("2026-12-23").status
    end

    test "Lisa accepts the week's link with a new card: it is held as a booked lesson's week, and so is the next week" do
      credit(60)
      book
      second = week("2026-12-23")
      with_payments do |fake|
        run_jobs("2026-12-17 09:05", CardHoldsJob)
        link = LessonLink.find_by!(lesson: second)
        at = t("2026-12-18 10:00")

        error = travel_to(at) { assert_raises(::Requests::Refused) { LessonLinks::Confirm.new(link, lisa, now: at).call } }
        assert_equal "card_needed", error.code
        # Only the one who pays can accept it.
        other = travel_to(at) { assert_raises(::Requests::Refused) { LessonLinks::Confirm.new(link, tom, now: at).call } }
        assert_equal "link_other_account", other.code

        give_card(lisa)
        result = travel_to(at) { LessonLinks::Confirm.new(link, lisa, now: at).call }
        assert_equal [ :confirmed, "confirmed" ], [ result.status, second.reload.status ]
        assert_equal [ 8000 ], fake.held.map(&:last)

        run_jobs("2026-12-24 09:05", CardHoldsJob)
        assert_equal [ 8000, 8000 ], fake.held.map(&:last)
        assert_equal "confirmed", week("2026-12-30").status
        assert_equal 1, LessonLink.count
        run_jobs("2026-12-23 09:05", CardChargesJob)
        assert_equal [ 8000 ], fake.captured.map(&:last)
      end
    end

    test "Tom's weekly lesson stays his once Lisa removes him: he still accepts the week that goes out as a link" do
      CoachStudent.create!(coach_profile: coach, payer: tom, learner: chloe, joined_on: Date.new(2026, 12, 1))
      GuardianLink.find_or_create_by!(parent: lisa, learner: chloe)
      GuardianLink.where(parent: tom).update_all(invited_by_id: lisa.id)
      credit(60, payer: tom)
      his = { learner_id: chloe.id, payer_id: tom.id }
      book(student: his)
      ParentLinks.remove(lisa, chloe, tom.id, now: now)
      with_payments do
        run_jobs("2026-12-17 09:05", CardHoldsJob)
        give_card(tom)
        at = t("2026-12-18 10:00")
        link = LessonLink.find_by!(lesson: week("2026-12-23"))
        assert_equal :confirmed, travel_to(at) { LessonLinks::Confirm.new(link, tom, now: at).call }.status
      end

      credit(60, payer: tom)
      assert_nil offer(student: his)
      assert_equal "not_parent", assert_raises(::Requests::Refused) { book(student: his, starts_at: "2026-12-18T08:00:00+08:00") }.code
    end

    test "a week accepted and then left with no hold and no card goes out again through the same link; one whose hold is lost close to the lesson is the coach's to decide" do
      credit(60)
      book
      second = week("2026-12-23")
      with_payments do
        run_jobs("2026-12-17 09:05", CardHoldsJob)
        card = give_card(lisa)
        at = t("2026-12-18 10:00")
        travel_to(at) { LessonLinks::Confirm.new(LessonLink.find_by!(lesson: second), lisa, now: at).call }

        # Sat 19 Dec: the card is taken off and the hold let go, well before the lesson's deadline.
        card.update!(status: "disabled")
        travel_to(t("2026-12-19 10:00")) { Payments::ReleaseHold.new(second.card_payments.sole, now: Time.current).call }
        run_jobs("2026-12-19 10:05", CardHoldsJob)
        assert_equal [ "waiting_for_student", 1, 2 ], [ second.reload.status, LessonLink.where(lesson: second).count, Notification.where(kind: "week_sent_as_link").count ]

        # Accepted again with a new card, which then loses its hold 2 hours before the lesson.
        new_card = give_card(lisa)
        travel_to(t("2026-12-20 10:00")) { LessonLinks::Confirm.new(second.lesson_link, lisa, now: Time.current).call }
        new_card.update!(status: "disabled")
        travel_to(t("2026-12-23 06:00")) { Payments::ReleaseHold.new(second.card_payments.where(status: "held").sole, now: Time.current).call }
        run_jobs("2026-12-23 06:05", CardHoldsJob)
        assert_equal [ "confirmed", 2 ], [ second.reload.status, Notification.where(kind: "week_sent_as_link").count ]
        assert LostHold.exists?(lesson: second)
      end
    end

    test "a week's link nobody accepts closes at the lesson's end with nothing charged, and the next week goes out too" do
      credit(90)
      book
      second = week("2026-12-23")
      with_payments do |fake|
        run_jobs("2026-12-17 09:05", CardHoldsJob)
        # The 30 minutes of credit it had stay with it while it waits.
        assert_equal [ "waiting_for_student", 30, 0 ], [ second.reload.status, second.reserved_credit_minutes, left ]
        assert_equal 4000, Lessons::Payment.new(second, now: t("2026-12-17 09:06"), confirming: lisa).card_cents

        travel_to(t("2026-12-23 09:01")) { LessonLinks::Expire.new(now: Time.current).call }
        run_jobs("2026-12-23 09:05", CardChargesJob, CardHoldsJob)
        assert_equal [ "cancelled", "no_answer_from_student", false ], [ second.reload.status, second.cancellation.reason, second.cancellation.charged? ]
        assert_nil second.unpaid_charge
        assert_empty fake.held
        assert_empty fake.captured
        assert_equal "active", series.status

        # Its credit went back and the next week took it; that week is still not covered, so it goes out as a link too.
        run_jobs("2026-12-24 09:05", CardHoldsJob)
        third = week("2026-12-30")
        assert_equal [ "waiting_for_student", 30 ], [ third.status, third.reserved_credit_minutes ]
        assert_equal 2, Notification.where(kind: "week_sent_as_link").count
      end
    end

    test "sent twice it is booked once: one weekly lesson, one notice, the credit reserved once" do
      credit(300)
      first = book
      again = book(at: now + 5.seconds)

      assert_equal first, again
      assert_not again.previously_new_record?
      assert_equal [ 1, 4, 1 ], [ RecurringSeries.where.not(coach_confirmed_at: nil).count, weeks.size, Notification.where(kind: "lesson_booked_by_coach").count ]
      assert_equal [ 240, 60 ], [ CreditUse.where(lesson: weeks).sum(:minutes), left ]
    end

    test "the one who pays is told at once, and the lesson's page says who booked it" do
      credit(60)
      first = book
      notice = Notification.where(kind: "lesson_booked_by_coach").sole
      assert_equal [ lisa, first, series, "student" ], [ notice.user, notice.lesson, notice.recurring_series, notice.side ]
      message = Push::Words.new(notice).message
      assert_equal [ "Chloe's weekly lesson is booked",
                     "Daniel booked Chloe's weekly lesson, Wednesdays at 8:00 am from Wed 16 Dec. It is paid with your credit, " \
                     "and by card once the credit runs out. Free to cancel until Tue 15 Dec, 8:00 am.",
                     "/my/lessons/#{first.id}" ], [ message.title, message.body, message.address ]
      assert_equal "Chloe's weekly lesson, Wednesdays at 8:00 am from Wed 16 Dec, is booked. Lisa has been told and can cancel free until Tue 15 Dec, 8:00 am.",
                   BookConfirmed.booked_line(first)

      page = ->(lesson, user, at) { Student::LessonPage.new(lesson, user, now: at).intro }
      assert_equal "Daniel booked this weekly lesson, paid with your credit. Free to cancel until Tue 15 Dec, 8:00 am. You book the court.", page.call(first, lisa, now)
      assert_equal "Daniel booked this weekly lesson, paid with Lisa's credit. Free to cancel until Tue 15 Dec, 8:00 am.", page.call(first, tom, now)
      # A week the credit doesn't cover doesn't say the credit pays for it.
      assert_equal "Daniel booked this weekly lesson. Free to cancel until Tue 22 Dec, 8:00 am. You book the court.", page.call(week("2026-12-23"), lisa, now)
      assert_equal "You book the court.", page.call(first, lisa, t("2026-12-15 08:01"))
      assert_nil page.call(first, tom, t("2026-12-15 08:01")), "Lisa books it"
      assert_nil page.call(first, lisa, first.starts_at), "it has started"
    end

    test "cancelling one week in the 24 hours after being told is free, even inside the coach's window" do
      credit(120)
      # Sun 13 Dec, 9:00 am: just over 24 hours away, already inside Daniel's 24-hour window.
      first = book(starts_at: "2026-12-13T09:00:00+08:00")
      assert_equal now + 24.hours, first.cancellation_window_closes_at

      cancel(lisa, first, "this_lesson", "2026-12-12 20:00")
      assert_equal [ "cancelled", false, "active" ], [ first.reload.status, first.cancellation.charged?, series.status ]
      assert_equal [ [ 60, "returned" ] ], first.credit_uses.pluck(:minutes, :status)
    end

    test "cancelling the whole weekly lesson in the 24 hours is free for every week, and all the credit goes back" do
      credit(150)
      give_card(lisa)
      first = book(starts_at: "2026-12-13T09:00:00+08:00")
      booked = weeks

      with_payments do |fake|
        cancel(lisa, first, "all_later", "2026-12-12 20:00")
        run_jobs("2026-12-12 20:05", CardChargesJob, CardHoldsJob)
        assert_empty fake.held
        assert_empty fake.captured
      end
      assert_equal [ "cancelled" ], booked.map { _1.reload.status }.uniq
      assert_equal [ false ], booked.map { _1.cancellation.charged? }.uniq
      assert_equal [ "cancelled", 150 ], [ series.status, left ]
      assert_empty CreditUse.where(lesson: booked, status: %w[reserved used])
      # No more weeks are made.
      run_jobs("2026-12-20 03:17", ExtendSeriesJob)
      assert_equal booked.size, series.lessons.count
    end

    test "after the 24 hours the coach's usual rules apply: a week inside the window is charged, from credit or from the card" do
      credit(60)
      give_card(lisa)
      first = book(starts_at: "2026-12-13T09:00:00+08:00")

      with_payments do |fake|
        # Sun 13 Dec, 8:50 am: past the 24 hours, 10 minutes before the lesson.
        cancel(lisa, first, "this_lesson", "2026-12-13 08:50")
        run_jobs("2026-12-13 08:55", CardChargesJob)
        assert_equal [ true, [ [ 60, "used" ] ] ], [ first.reload.cancellation.charged?, first.credit_uses.pluck(:minutes, :status) ]
        assert_empty fake.captured

        # The second week, on the card: held 6 days before, cancelled 2 hours before it starts.
        second = weeks.second
        run_jobs("2026-12-14 09:05", CardHoldsJob)
        cancel(lisa, second, "this_lesson", "2026-12-20 07:00")
        run_jobs("2026-12-20 07:05", CardChargesJob, CardHoldsJob)
        assert_equal [ true, [ 8000 ] ], [ second.reload.cancellation.charged?, fake.captured.map(&:last) ]
        assert_nil second.unpaid_charge
      end
    end

    test "cancelling the whole weekly lesson after the 24 hours: the week inside the window is charged, later weeks are free" do
      credit(180)
      first = book(starts_at: "2026-12-13T09:00:00+08:00")
      booked = weeks

      cancel(lisa, first, "all_later", "2026-12-13 08:50")
      assert_equal [ true ] + [ false ] * (booked.size - 1), booked.map { _1.reload.cancellation.charged? }
      assert_equal [ [ 60, "used" ] ], first.credit_uses.pluck(:minutes, :status)
      assert_equal [ "cancelled", 120 ], [ series.status, left ]
      assert_operator booked.size, :>=, 3
    end

    test "the other parent can cancel a week and the whole weekly lesson, and the credit goes back to the one who paid" do
      credit(240)
      first = book
      tom
      cancel(tom, first, "this_lesson", "2026-12-12 10:00")
      assert_equal [ "cancelled", 60, 0 ], [ first.reload.status, left, left(tom) ]

      cancel(tom, week("2026-12-23"), "all_later", "2026-12-12 10:05")
      assert_equal [ "cancelled", 240, 0 ], [ series.status, left, left(tom) ]
      assert_equal [ lisa ], Notification.where(kind: "lesson_changed_by_parent").map(&:user).uniq
    end

    test "the coach cancelling a week or the rest gives the credit back, and in the 24 hours so does cancelling because the student asked" do
      credit(600)
      first = book(starts_at: "2026-12-13T09:00:00+08:00")
      booked = weeks
      at = t("2026-12-12 12:00")
      travel_to(at) { CancelByCoach.new(coach, first, reason: "student_asked", scope: "this_lesson", now: at).call }
      assert_equal [ false, [ [ 60, "returned" ] ] ], [ first.reload.cancellation.charged?, first.credit_uses.pluck(:minutes, :status) ]

      travel_to(at) { CancelByCoach.new(coach, booked.second, reason: "other", scope: "all_later", note: "Moving away", now: at).call }
      assert_equal [ "cancelled", 600 ], [ series.status, left ]
    end

    # A week that waits as a lesson link is within 6 days, so it comes after a booked week only when
    # that week was moved later. Lisa has 1 hour: the first week (Wed 16 Dec) is paid with it and moved
    # to Thu 24 Dec; the second (Wed 23 Dec) goes out as a link on Thu 17 Dec. Tue 22 Dec, 9:00 am is
    # inside the coach's window for it.
    def with_a_week_waiting
      credit(60)
      first = book
      travel_to(t("2026-12-15 09:00")) { first.move_to!(t("2026-12-24 08:00"), t("2026-12-24 09:00")) }
      second = week("2026-12-23")
      with_payments do |fake|
        run_jobs("2026-12-17 09:05", CardHoldsJob)
        assert_equal "waiting_for_student", second.reload.status
        travel_to(t("2026-12-22 09:00")) { yield first, second, Time.current }
        run_jobs("2026-12-22 09:05", CardChargesJob, CardHoldsJob)
        assert_empty fake.captured
      end
      assert_equal false, second.reload.cancellation.charged?
      assert_nil second.unpaid_charge
      assert_empty Reminders::Waiting.new(now: t("2026-12-22 09:06")).things.select { _1.kind == "link" }
    end

    test "a week waiting as a lesson link is never charged when the student cancels the whole weekly lesson" do
      with_a_week_waiting do |first, second, at|
        lines = Student::CancelPage.new(first, scope: "all_later", now: at, user: lisa).lines
        assert_equal [ 4, [ false ] ], [ lines.size, lines.map(&:charged).uniq ]

        cancelled = CancelByStudent.new(lisa, first, scope: "all_later", now: at).call
        assert_includes cancelled, second
        assert_equal [ "cancelled", "link_declined", "cancelled" ], [ second.reload.status, second.cancellation.reason, series.status ]
      end
    end

    test "nor when the coach cancels the rest because the student asked: the link is taken back, with no penalty point" do
      with_a_week_waiting do |first, second, at|
        # From the week that waits, the coach only takes the link back.
        error = assert_raises(::Requests::Refused) { CancelByCoach.new(coach, second, reason: "other", scope: "all_later", now: at).call }
        assert_equal "invalid_scope", error.code
        assert_equal({ withdraw: true, reasons: { "this_lesson" => [] } }, Coach::LessonDetails.new(coach, second, now: at).call[:cancel])
        assert_equal 4, Coach::CancellationPreview.new(coach, first, reason: "student_asked", scope: "all_later", now: at).call[:lessons_count]

        CancelByCoach.new(coach, first, reason: "student_asked", scope: "all_later", now: at).call
        assert_equal [ "cancelled", "coach", "cancelled" ], [ second.reload.status, second.cancellation.reason, series.status ]
        assert_empty PenaltyPoint.where(lesson: weeks)
      end
    end

    test "the coach takes back one week that waits as a link, and the weekly lesson goes on" do
      credit(60)
      book
      second = week("2026-12-23")
      with_payments { run_jobs("2026-12-17 09:05", CardHoldsJob) }
      at = t("2026-12-22 09:00")
      travel_to(at) { CancelByCoach.new(coach, second.reload, reason: "", scope: "this_lesson", now: at).call }
      assert_equal [ "cancelled", "coach", false, "active" ], [ second.reload.status, second.cancellation.reason, second.cancellation.charged?, series.status ]
    end

    test "a switched-off account is sent no link, and switching it off ends the weekly lesson free, a week that waits as a link too" do
      credit(60)
      book
      second = week("2026-12-23")
      with_payments do
        lisa.update_columns(switched_off_at: t("2026-12-16 12:00"))
        run_jobs("2026-12-17 09:05", CardHoldsJob)
        assert_equal [ "confirmed", 0 ], [ second.reload.status, LessonLink.count + Notification.where(kind: "week_sent_as_link").count ]

        lisa.update_columns(switched_off_at: nil)
        run_jobs("2026-12-17 09:10", CardHoldsJob)
        assert_equal "waiting_for_student", second.reload.status

        travel_to(t("2026-12-18 10:00")) do
          lisa.update_columns(switched_off_at: Time.current)
          SwitchedOff::Close.new(lisa, now: Time.current).call
        end
      end
      assert_equal "cancelled", series.status
      assert_equal %w[cancelled cancelled cancelled], weeks.drop(1).map(&:status)
      assert_empty series.lessons.where(status: Lesson::OPEN_STATUSES).where("ends_at > ?", t("2026-12-18 10:00"))
      assert_equal [ false ], Cancellation.where(lesson: weeks).map(&:charged?).uniq
      assert_empty Reminders::Waiting.new(now: t("2026-12-18 10:01")).things.select { _1.kind == "link" }
    end

    test "a switched-off student isn't booked, and the offer says nothing about them" do
      credit(300)
      lisa.update_columns(switched_off_at: now)
      assert_no_difference([ "Lesson.count", "RecurringSeries.count" ]) { assert_equal "person_switched_off", refusal.code }
      assert_nil offer
    end

    test "the credit must cover the first lesson, and a refusal leaves nothing behind" do
      credit(30)
      assert_no_difference([ "Lesson.count", "RecurringSeries.count", "CreditUse.count", "Notification.count" ]) do
        error = refusal
        assert_equal [ "confirm_credit", "Lisa has 30 min of tennis credit left, which doesn't cover the first lesson. Send it as a lesson link." ],
                     [ error.code, error.message ]
        assert_equal "confirm_notice", refusal(starts_at: "2026-12-13T08:30:00+08:00").code
        assert_equal "confirm_place", refusal(place_chosen_by: "student", location_name: "").code
        assert_equal "confirm_student", refusal(student: { new: true }).code
      end

      # The balance counted more than the first lesson could reserve: the weekly lesson isn't left running.
      counted = Credits::Balance.new(minutes: 120, expires_on: Date.new(2030, 1, 1), expiring_minutes: 120)
      Credits.stub(:balance, counted) do
        assert_no_difference([ "Lesson.count", "RecurringSeries.count", "CreditUse.count", "Notification.count" ]) do
          assert_equal "confirm_credit", refusal.code
        end
      end
      assert_equal 30, left
    end

    test "the weekly time is checked as a weekly lesson link's: a first week that is taken, or a time another weekly lesson holds, is refused" do
      credit(300)
      create_confirmed(learner: :marcus, starts_at: t("2026-12-16 08:30"), ends_at: t("2026-12-16 09:30"))
      assert_no_difference("RecurringSeries.count") { assert_equal "time_taken", refusal.code }
      # Ravi's Mondays at 7:00 pm.
      assert_no_difference("RecurringSeries.count") { assert_equal "held_by_series", refusal(starts_at: "2027-02-01T19:00:00+08:00").code }
    end

    test "a later week that is taken is skipped, and a waiting request for one of its weeks is declined" do
      credit(300)
      create_confirmed(learner: :marcus, starts_at: t("2026-12-23 08:30"), ends_at: t("2026-12-23 09:30"))
      request = create_request(learner: :marcus, starts_at: t("2026-12-30 08:00"), ends_at: t("2026-12-30 09:00"))
      book

      assert_equal [ t("2026-12-16 08:00"), t("2026-12-30 08:00"), t("2027-01-06 08:00") ], weeks.map(&:starts_at)
      assert_equal [ "skipped", "taken" ], series.series_weeks.sole.then { [ _1.status, _1.reason ] }
      assert_equal "declined", request.reload.status
      assert_equal [ 60, 60, 60 ], reserved
    end

    test "the offer names everyone whose request the weekly lesson declines, whichever week they asked for" do
      credit(120)
      create_request(learner: :marcus, starts_at: t("2027-02-10 08:30"), ends_at: t("2027-02-10 09:30"))   # its ninth week
      create_request(learner: :priya, starts_at: t("2027-02-11 08:30"), ends_at: t("2027-02-11 09:30"))    # another day
      lines = offer[:lines]
      assert_equal "Marcus Tan asked for a time this lesson takes. Booking it declines that request and says the time is taken.", lines.last
      before = Notification.ids
      book
      assert_equal [ "Marcus Tan" ], Notification.where.not(id: before).where(kind: "time_taken").includes(:user).map { _1.user.name }
    end

    test "the offer: the words for a weekly lesson, and why it goes out as a lesson link" do
      credit(300)
      assert_equal({ allowed: true, button: "Book as confirmed",
                     line: "Has Lisa already agreed to this weekly lesson? Book it as confirmed and Lisa doesn't need to accept. " \
                           "The lessons are paid with Lisa's tennis credit, 5 h now, then by Lisa's saved card.",
                     question: "Book this weekly lesson as confirmed?",
                     heading: "Send a lesson or book it as confirmed",
                     price_note: "If you send it, Lisa sees the price before confirming. If you book it as confirmed, the lessons are paid " \
                                 "with Lisa's tennis credit, 5 h now, then by Lisa's saved card.",
                     lines: [ "Only do this if Lisa has agreed to it. Lisa isn't asked to accept.",
                              "The lessons are paid with Lisa's tennis credit, 5 h now. No card is charged while the credit lasts.",
                              "Once the credit runs out, each lesson is paid by Lisa's saved card. If Lisa has no saved card, " \
                              "that lesson goes to Lisa as a lesson link to accept and pay, and you are told.",
                              "Lisa is told now and can cancel free for 24 hours. After that, your usual cancellation rules apply." ] },
                   offer)

      CreditBatch.update_all(minutes: 30)
      assert_equal({ allowed: false, line: "Lisa has 30 min of tennis credit left, which doesn't cover the first lesson. Send it as a lesson link.",
                     price_note: "Lisa sees the price before confirming. The lessons are paid with Lisa's tennis credit, 30 min now, " \
                                 "then by Lisa's saved card." }, offer)
    end
  end
end
