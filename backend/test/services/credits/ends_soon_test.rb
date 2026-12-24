require "test_helper"

module Credits
  # The notice before credit ends (Joshua's Q26). Sarah Koh has credit with Daniel for tennis. It is Sat 12 Dec 2026,
  # 10:09 am, when the hourly job runs, so credit up to Sat 26 Dec is said now.
  class EndsSoonTest < ActiveSupport::TestCase
    include ActiveJob::TestHelper

    setup do
      travel_to t("2026-12-12 10:09")
      CreditBatch.where(expires_on: ..Date.new(2027, 3, 31)).destroy_all
      CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    end

    def daniel = coach_profiles(:daniel)
    def sarah = users(:sarah_koh)
    def credit(minutes, ends, **more) = give_credit(sarah, minutes, expires_on: Date.iso8601(ends), **more)
    def told = Notification.where(kind: "credit_ends_soon").order(:created_at)
    def said = told.map { _1.data.values_at("minutes_left", "expires_on") }

    # The hourly job, at that time.
    def run_at(time = nil)
      travel_to t(time) if time
      PackageCreditsJob.perform_now
    end

    def book(starts_at, minutes: 60)
      create_confirmed(learner: :sarah_koh, starts_at: t(starts_at), ends_at: t(starts_at) + minutes.minutes)
    end

    test "14 days before, once: how much isn't booked and until when" do
      credit(120, "2026-12-27")
      run_at
      assert_empty said, "15 days before"
      run_at "2026-12-13 10:09"
      assert_equal [ [ 120, "2026-12-27" ] ], said
      assert_equal [ sarah, "Your credit expires soon", "2 h of your tennis credit with Daniel isn't booked yet and expires on Sun 27 Dec. " \
                                                       "Book by then to use it. The lesson itself can be later." ],
                   told.sole.then { [ _1.user, _1.title, _1.body ] }
      run_at "2026-12-13 11:09"
      run_at "2026-12-27 10:09"
      assert_equal 1, told.count
    end

    test "only between 10 am and 8 pm, and a day the jobs were down is made up" do
      credit(60, "2026-12-26")
      [ "2026-12-12 20:09", "2026-12-13 02:09", "2026-12-13 09:09" ].each { run_at _1 }
      assert_empty said
      run_at "2026-12-13 19:09"
      assert_equal [ [ 60, "2026-12-26" ] ], said
    end

    test "one notice for each coach and last day, whatever the number of batches" do
      credit(60, "2026-12-20")
      credit(30, "2026-12-20", source: "weather")
      credit(60, "2026-12-21")
      credit(60, "2026-12-20", coach_profile: coach_profiles(:mei))
      2.times { run_at }
      assert_equal [ [ 60, "2026-12-20" ], [ 60, "2026-12-21" ], [ 90, "2026-12-20" ] ], said.sort
      # More that ends on a day already said isn't said again.
      credit(60, "2026-12-21")
      run_at
      assert_equal 3, told.count
    end

    test "credit that is booked isn't counted, and is said if it comes free again" do
      credit(120, "2026-12-20")
      credit(60, "2026-12-22")
      book("2026-12-16 09:00", minutes: 90)
      late = book("2026-12-29 09:00")
      last = book("2026-12-30 09:00", minutes: 30)
      # 1 h 30 min and 30 min of the first, 30 min and 30 min of the second.
      run_at
      assert_empty said
      Cancellation.create!(lesson: last, reason: "student", inside_window: false, cancelled_by: sarah, cancelled_at: Time.current)
      last.update!(status: "cancelled")
      run_at
      assert_equal [ [ 30, "2026-12-22" ] ], said
      travel_to t("2026-12-23 10:09")
      assert_equal 60, late.reload.reserved_credit_minutes, "booked credit is still the lesson's after its last day"
    end

    test "a run that stops halfway tells nobody twice and nobody never" do
      credit(60, "2026-12-20")
      credit(60, "2026-12-21")
      record = Notify.method(:record)
      reports = Notify.stub(:record, ->(**notice) { record.call(**notice).tap { raise "stopped" if notice[:data][:expires_on] == "2026-12-20" } }) do
        capture_error_reports(RuntimeError) { run_at }
      end
      assert_equal [ 1, [ [ 60, "2026-12-21" ] ] ], [ reports.size, said ]
      2.times { run_at }
      assert_equal [ [ 60, "2026-12-20" ], [ 60, "2026-12-21" ] ], said.sort
    end

    test "staff extend it afterwards: a new notice before the new last day" do
      batch = credit(60, "2026-12-20")
      run_at
      Admin::ExtendCredit.call(batch, to: Date.new(2027, 1, 20), reason: "Injured", by: users(:priya), now: Time.current)
      run_at "2027-01-05 10:09"
      assert_equal 1, told.count
      run_at "2027-01-06 10:09"
      assert_equal [ [ 60, "2026-12-20" ], [ 60, "2027-01-20" ] ], said
    end

    test "credit moved from the old app that ends sooner is said at the first run, with its true last day" do
      credit(60, "2026-12-12", source: "moved")
      credit(30, "2026-12-13", source: "moved")
      credit(45, "2026-12-11", source: "moved")
      run_at
      assert_equal [ "1 h of your tennis credit with Daniel isn't booked yet and expires today, Sat 12 Dec. Book by then to use it. The lesson itself can be later.",
                     "30 min of your tennis credit with Daniel isn't booked yet and expires tomorrow, Sun 13 Dec. Book by then to use it. The lesson itself can be later." ],
                   told.map(&:body).sort
      # What it says is true: booked on the last day, the credit pays for a later lesson.
      assert_equal 60, book("2026-12-30 09:00").reserved_credit_minutes
    end

    test "only the parent whose credit it is, and nobody whose account is shut" do
      give_credit(users(:lisa), 60, expires_on: Date.new(2026, 12, 20))
      batch = credit(60, "2026-12-20")
      sarah.update_columns(switched_off_at: Time.current)
      run_at
      assert_equal [ users(:lisa) ], told.map(&:user)
      # On again before the last day: it is said then.
      sarah.update_columns(switched_off_at: nil)
      run_at
      assert_equal [ users(:lisa), sarah ].map(&:id).sort, told.map(&:user_id).sort
      assert_equal batch.expires_on, batch.reload.ends_soon_told_for
    end

    # What the notice says when Sarah can't book: the fact, and never "book".
    def why_not
      credit(60, "2026-12-20")
      run_at
      told.sole.data["why_not"].tap { assert_no_match(/Book by then/, told.sole.body) }
    end

    test "a coach whose account is off, or closed" do
      daniel.user.update_columns(closed_at: Time.current)
      assert_equal "coach_off", why_not
    end

    test "a coach away for all the days that can be booked" do
      CoachHoliday.create!(coach_profile: daniel, starts_on: Date.new(2026, 12, 12), ends_on: Date.new(2027, 1, 31))
      assert_equal "no_times", why_not
    end

    test "a coach away until after the last day, with times later on, can still be booked" do
      CoachHoliday.create!(coach_profile: daniel, starts_on: Date.new(2026, 12, 12), ends_on: Date.new(2026, 12, 27))
      credit(60, "2026-12-20")
      run_at
      assert_nil told.sole.data["why_not"]
    end

    test "a coach Sarah has blocked" do
      Conversation.find_or_create_by!(coach_profile: daniel, person: sarah).update!(blocked_by_person_at: Time.current)
      assert_equal "blocked", why_not
    end

    test "a student HiCoach stopped booking" do
      BookingStop.create!(user: sarah, stopped_by: users(:priya), reason: "Two card disputes", stopped_at: Time.current)
      assert_equal "stopped", why_not
    end

    test "a student who still owes for a lesson" do
      with_payments do
        lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-08 09:00"), ends_at: t("2026-12-08 10:00"), status: "completed")
        Payments::Unpaid.record(lesson, nil, now: lesson.ends_at)
        assert_equal "owed", why_not
      end
    end

    test "a push held up until the credit has ended isn't sent" do
      credit(60, "2026-12-13")
      run_at
      assert_not told.sole.over?(t("2026-12-13 23:59"))
      assert told.sole.over?(t("2026-12-14 00:00"))
    end
  end
end
