require "test_helper"
require "minitest/mock"
require "support/explore_world"

# A coach closes their own account (spec, "A coach who leaves", built 22 Dec 2026).
#
# Joshua, 21 Dec 2026: "if they have outstanding, they cannot close their account", and "A coach who
# closes their account with nothing outstanding: the profile and booking page are hidden at once,
# the chats stay to read only, and a wallet above zero is paid on the next Sunday as usual."
# Outstanding, decided 7 and 11 Dec 2026: unused package credits held by their students, upcoming
# confirmed lessons, and a wallet balance below zero.
#
# Ben Ong has just signed up: no lessons, no earnings, nothing outstanding. It is Sat 12 Dec 2026,
# 8:45 am, so a withdrawal made now is paid on Sun 13 Dec.
module Coach
  class CloseAccountTest < ActiveJob::TestCase
    include IdsChecked
    include ExploreWorld

    def now = t("2026-12-12 08:45")
    def ben = coach_profiles(:new_coach)
    def user = users(:new_coach)
    def sarah = users(:sarah_koh)

    setup do
      travel_to now
      @store = MediaStore.current = MediaStore::Fake.new
    end
    teardown { MediaStore.current = MediaStore::Fake.new }

    # The closing is the login's (Identity::CloseAccount); these tests are of the coach's side of it.
    def closing(coach, now: Time.current) = Identity::CloseAccount.new(coach.user, now: now)
    def screen = closing(ben.reload).call
    def items = screen[:outstanding]&.fetch(:items) || []
    def codes = items.map { _1[:code] }
    def item(code) = items.find { _1[:code] == code }&.values_at(:line, :where)
    # The app's screen the row opens, or nil for a row that is plain text.
    def address(code) = items.find { _1[:code] == code }.fetch(:address)
    def close(word = "CLOSE") = closing(ben.reload).close!(word)

    # The coach is told the same when they try: nothing is closed.
    def assert_not_closed
      error = assert_raises(::Requests::Refused) { close }
      assert_equal [ "close_outstanding", 409, "Something is still outstanding, so your account can't be closed yet." ],
                   [ error.code, error.http_status, error.message ]
      assert_nil user.reload.closed_at
      assert_nil screen[:confirm], "no word to type while something is outstanding"
    end

    def lesson(from, **more) = create_confirmed(learner: :sarah_koh, coach_profile: ben, starts_at: t(from), ends_at: t(from) + 1.hour, **more)

    # Money in Ben's wallet from a lesson that ended at `ended`.
    def earn(cents, ended:, **more)
      taught = lesson(ended, status: "completed").tap { _1.update_columns(starts_at: t(ended) - 1.hour, ends_at: t(ended)) }
      CoachEarning.create!({ coach_profile: ben, lesson: taught, source: "lesson_charge", amount_cents: cents, earned_at: t(ended) }.merge(more))
    end

    def bank = CoachBankAccount.create!(coach_profile: ben, recipient_id: "ben_test", bank: "dbs", last4: "9876")

    test "with nothing outstanding the screen says what closing does, what is kept, and the word to type" do
      assert_equal(
        { title: "Close your account",
          does: { title: "What closing does",
                  lines: [ "Your profile and booking page are hidden at once. Nobody can find you or book you.",
                           "Your students can still read their chats with you. Nobody can send new messages.",
                           "Your wallet is empty, so nothing is paid out.",
                           "Your photo, showcase video, WhatsApp number and password are deleted at once.",
                           "You are signed out on every phone and browser. This account can't be opened again.",
                           "To come back later, sign in with Google or Apple and the same email: you start a new account with nothing in it." ] },
          own_events: nil,
          kept: { title: "What HiCoach keeps",
                  lines: [ "Your name and email stay on your lessons and money records for 7 years, because the law requires it. " \
                           "The people you had lessons or chats with still see your name there.",
                           "Chat messages are deleted 2 years after they were sent.",
                           "Reports, and blocks in your chats, are deleted 2 years after your account closes." ] },
          outstanding: nil,
          confirm: { word: "CLOSE", label: "Type CLOSE to confirm", button: "Close my account", line: "Closing can't be undone." } },
        screen
      )
    end

    test "the screen names the Sunday a wallet above zero is paid, and the bank account where payouts are sent" do
      earn(7612, ended: "2026-12-09 19:00")
      assert_equal "The S$76.12 in your wallet is paid on Sun 13 Dec, as usual.", screen.dig(:does, :lines, 2)

      with_payments do
        assert_equal "The S$76.12 in your wallet can't be paid until you add a bank account.", screen.dig(:does, :lines, 2)
        assert_equal "bank_account_needed", assert_raises(::Requests::Refused) { Withdraw.new(ben, now: Time.current).call }.code

        bank
        assert_equal "The S$76.12 in your wallet is paid to your DBS / POSB account ending 9876 on Sun 13 Dec, as usual.", screen.dig(:does, :lines, 2)
        assert_equal "The bank account you were paid to, as its bank and last 4 digits, stays on your payout records.", screen.dig(:kept, :lines, 1)
      end
    end

    test "a withdrawal still to be paid is said, never that nothing is paid out" do
      earn(20_000, ended: "2026-12-05 10:00")
      Withdrawal.create!(coach_profile: ben, amount_cents: 20_000, requested_at: t("2026-12-11 10:00"), paid_on: Date.new(2026, 12, 13))
      assert_equal "S$200 is to be paid on Sun 13 Dec.", screen.dig(:does, :lines, 2)

      earn(7612, ended: "2026-12-09 19:00")
      assert_equal "The S$76.12 in your wallet is paid on Sun 13 Dec, as usual. S$200 is to be paid on Sun 13 Dec.", screen.dig(:does, :lines, 2)
    end

    test "money still pending is not called an empty wallet" do
      earn(7612, ended: "2026-12-11 19:00")
      assert_no_match(/empty/, screen.dig(:does, :lines).join(" "))
      assert_equal "S$76.12 from your latest lessons is still pending.", item("pending").first
    end

    # --- What stops a coach closing: decided ----------------------------------------------------

    test "decided: unused credit a student holds with the coach stops closing, and names the students" do
      give_credit(sarah, 120, coach_profile: ben)
      give_credit(users(:lisa), 60, coach_profile: ben, source: "weather")
      assert_equal [ "2 students still have unused credit with you: Lisa Moh and Sarah Koh.",
                     "Students. To leave before the credit is used, write to hello@hicoach.app." ], item("credit")
      assert_equal "/students", address("credit")
      assert_equal %w[credit], codes
      assert_not_closed

      # A package on offer is bought, or renews by itself, while the coach waits for the credit to be used.
      package = Package.create!(coach_profile: ben, sport: sports(:tennis), hours: 5, price_cents: 37_500)
      assert_equal "Students. To leave before the credit is used, write to hello@hicoach.app. " \
                   "Pause your packages too (Settings, Packages), so nobody buys or renews one.", item("credit").last
      package.update!(status: "paused")
      assert_no_match(/Pause/, item("credit").last)
    end

    test "credit that is used up, past its last day or paid back as money is not outstanding" do
      give_credit(sarah, 60, coach_profile: ben, expires_on: Date.new(2026, 12, 11))
      give_credit(sarah, 60, coach_profile: ben, paid_back_minutes: 60)
      assert_empty codes
    end

    test "decided: an upcoming confirmed lesson stops closing, and one under way does too" do
      lesson("2026-12-14 10:00")
      lesson("2026-12-12 08:00")
      assert_equal [ "You have 2 lessons still to come.", "Schedule. Teach or cancel each one first." ], item("lessons")
      assert_equal "/schedule", address("lessons")
      assert_equal %w[lessons], codes
      assert_not_closed
    end

    test "decided: a wallet below zero stops closing" do
      earn(-8000, ended: "2026-12-01 19:00", source: "refund")
      assert_equal [ "Your wallet is S$80 below zero.", "Wallet. Write to hello@hicoach.app to settle what you owe." ], item("owed")
      assert_equal "/wallet", address("owed")
      assert_equal %w[owed], codes
      assert_not_closed
    end

    test "a weekly lesson still running stops closing: its weeks are lessons to come" do
      RecurringSeries.create!(coach_profile: ben, sport: sports(:tennis), learner: learners(:sarah_koh), payer: sarah, weekday: 3,
                              start_minute: 1140, duration_minutes: 60, starts_on: Date.new(2026, 12, 16), status: "active", rate_cents: 8000)
      assert_equal [ "1 weekly lesson is still running.", "Schedule. End each weekly lesson first." ], item("weekly")
      assert_equal "/schedule", address("weekly")
      assert_not_closed
    end

    test "a group class still to come stops closing, with students in it or not" do
      GroupClass.create!(coach_profile: ben, sport: sports(:tennis), starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"),
                         location_name: "Kallang Tennis Centre", capacity: 4, min_students: 2, rates: { "2" => 6000, "3" => 5000, "4" => 5500 })
      assert_equal [ "You have a group class still to come, or a weekly class still running.", "Schedule. Cancel each one first." ], item("classes")
      assert_equal "/schedule", address("classes")
      assert_equal %w[classes], codes
      assert_not_closed
    end

    # --- What stops a coach closing: Recommended, Claude's choice, 22 Dec 2026 ---------------------

    # A login that also has student screens: test/services/identity/close_account_test.rb.

    test "choice: a request waiting for the coach's answer stops closing" do
      create_request(learner: :sarah_koh, coach_profile: ben, starts_at: t("2026-12-14 10:00"), ends_at: t("2026-12-14 11:00"))
      assert_equal [ "1 request is waiting for your answer.", "Schedule, under Requests. Answer each one first." ], item("requests")
      assert_equal "/schedule?show=requests", address("requests")
      assert_equal %w[requests], codes
      assert_not_closed
    end

    test "choice: a lesson link and a package link a student hasn't answered stop closing; a cancelled or bought one doesn't" do
      lesson("2026-12-14 10:00", status: "waiting_for_student", created_via: "payment_link")
      package = Package.create!(coach_profile: ben, sport: sports(:tennis), hours: 10, price_cents: 95_500)
      waiting = PackageLink.create!(coach_profile: ben, package: package)
      PackageLink.create!(coach_profile: ben, package: package, cancelled_at: now)
      assert_equal [ "1 lesson link and 1 package link you sent are waiting for a student.",
                     "Cancel each one, or wait for the student's answer." ], item("sent")
      assert_nil address("sent")
      assert_not_closed

      # Links of one kind are cancelled on one screen: the row opens it.
      Lesson.where(coach_profile: ben).update_all(status: "declined")
      assert_equal "/settings/packages", address("sent")
      waiting.update!(cancelled_at: now)
      Lesson.where(coach_profile: ben).update_all(status: "waiting_for_student")
      assert_equal "/schedule", address("sent")

      Lesson.where(coach_profile: ben).update_all(status: "declined")
      assert_empty codes

      # A link a student made for themself on the booking page was never sent: the coach can't see or
      # cancel it, and nothing is bought through it once the account is closed.
      PackageLink.create!(coach_profile: ben, package: package, payer: sarah, from_booking_page: true)
      assert_empty codes
    end

    test "choice: where cards are charged, a lesson that ended and isn't charged yet stops closing" do
      # Three days ago, so the 48 hours a student has to disagree are over.
      lesson("2026-12-09 07:00")
      assert_empty codes, "where payments are off nothing is ever charged, so nothing waits"

      with_payments do
        assert_equal [ "A lesson or class that ended, or was cancelled late, is still being charged.",
                       "Nothing to do. This takes a few minutes, or longer while a report about it waits. Then try again." ], item("settling")
        assert_nil address("settling")
        assert_equal %w[settling], codes
        assert_not_closed
      end
    end

    test "choice: a lesson HiCoach is still deciding about stops closing" do
      taught = lesson("2026-12-01 10:00", status: "completed")
      Disagreement.create!(lesson: taught, opened_by: user, side: "coach", opened_at: now, reason: "The student left early")
      assert_equal [ "HiCoach is still deciding about 1 lesson.", "You can close once HiCoach has decided." ], item("deciding")
      assert_nil address("deciding")
      assert_not_closed
    end

    test "choice: money still pending, inside the 48 hours a student has to contest, stops closing" do
      earn(7612, ended: "2026-12-11 19:00")
      assert_equal [ "S$76.12 from your latest lessons is still pending.",
                     "A student has 48 hours after a lesson to disagree with it. You can close your account after Sun 13 Dec, 7:00 pm." ],
                   item("pending")
      assert_nil address("pending")
      assert_equal %w[pending], codes
      assert_not_closed
    end

    test "money pending for longer, while HiCoach decides about its lesson, sends the coach to Wallet" do
      taught = earn(7612, ended: "2026-12-05 19:00").lesson
      Disagreement.create!(lesson: taught, opened_by: sarah, side: "student", opened_at: t("2026-12-06 10:00"), reason: "The coach left early")
      assert_equal [ "S$76.12 from your latest lessons is still pending.",
                     "Wallet shows the day it becomes available. Close your account after that." ], item("pending")
      assert_equal "/wallet", address("pending")
    end

    # Booked with credit HiCoach gave, or with a code for the whole price: nothing reaches the wallet,
    # and the student can disagree with the lesson all the same.
    test "choice: a lesson that ended less than 48 hours ago stops closing even when it earned the coach nothing" do
      taught = lesson("2026-12-12 07:00", status: "completed")
      assert_empty CoachEarning.where(coach_profile: ben)
      assert Disagreements.open?(taught, side: "student", now: Time.current)
      assert_equal [ "A lesson or class of yours ended less than 48 hours ago.",
                     "A student has 48 hours after a lesson to disagree with it. You can close your account after Mon 14 Dec, 8:00 am." ],
                   item("pending")
      assert_equal %w[pending], codes
      assert_not_closed

      # Mon 14 Dec, 8:00 am: the student can no longer disagree, and the coach can close.
      travel_to t("2026-12-14 08:00")
      assert_not Disagreements.open?(taught.reload, side: "student", now: Time.current)
      assert_empty codes
      close
      assert user.reload.closed_at
    end

    test "choice: a group class that ended less than 48 hours ago stops closing, and a lesson the coach cancelled late does while the student can disagree" do
      held = GroupClass.create!(coach_profile: ben, sport: sports(:tennis), starts_at: t("2026-12-11 09:00"), ends_at: t("2026-12-11 10:00"),
                                location_name: "Kallang Tennis Centre", capacity: 4, min_students: 2, rates: { "2" => 6000, "3" => 5000, "4" => 5500 })
      assert_equal "A student has 48 hours after a lesson to disagree with it. You can close your account after Sun 13 Dec, 10:00 am.",
                   item("pending").last
      held.update_columns(status: "cancelled")
      assert_empty codes

      # Ben cancelled Tuesday's lesson late "because the student asked", which is charged: Sarah can
      # disagree until 48 hours after the time it was booked for.
      late = lesson("2026-12-15 10:00", status: "cancelled")
      Cancellation.create!(lesson: late, reason: "student", inside_window: true, cancelled_by: user, cancelled_at: now)
      assert_equal "A student has 48 hours after a lesson to disagree with it. You can close your account after Thu 17 Dec, 11:00 am.",
                   item("pending").last
      assert_not_closed
    end

    test "choice: a payout on hold, or one the bank turned away, stops closing; one waiting for its Sunday doesn't" do
      earn(7612, ended: "2026-12-01 19:00")
      withdrawal = Withdraw.new(ben, now: now).call
      assert_empty codes

      withdrawal.update!(held_at: now, held_by: users(:nina), held_reason: "Checking the bank account")
      assert_equal [ "A withdrawal of S$76.12 is on hold while HiCoach checks it.", "You can close once HiCoach has released it." ], item("payout")
      assert_nil address("payout")
      assert_not_closed

      withdrawal.update!(held_at: nil, held_by: nil, held_reason: nil, status: "failed")
      assert_equal [ "A withdrawal of S$76.12 couldn't be paid.",
                     "Settings, Bank account. Check the account, and close once the withdrawal has been sent again." ], item("payout")
      assert_equal "/settings/bank-account", address("payout")
      assert_not_closed
    end

    test "choice: where payouts are sent, a wallet above zero with no bank account stops closing" do
      earn(7612, ended: "2026-12-01 19:00")
      with_payments do
        assert_equal [ "Your wallet has S$76.12 and no bank account to pay it to.", "Settings, Bank account. Add one first." ], item("bank")
        assert_equal "/settings/bank-account", address("bank")
        assert_not_closed

        bank
        assert_empty codes
      end
    end

    # --- Closing --------------------------------------------------------------------------------

    test "the word must be typed: anything else closes nothing" do
      [ "", "close it", nil, "DELETE" ].each do |typed|
        error = assert_raises(::Requests::Refused) { close(typed) }
        assert_equal [ "close_word", 422, "Type CLOSE to close your account." ], [ error.code, error.http_status, error.message ]
      end
      assert_nil user.reload.closed_at

      assert_equal({ notice: "Your HiCoach account is closed." }, close(" close "))
      assert_equal now, user.reload.closed_at
    end

    test "closing shuts the account by the one rule, ends every sign-in and deletes what the retention policy says is deleted at once" do
      ben.update!(photo_key: "coaches/#{ben.id}/photo/a.jpg", video_key: "coaches/#{ben.id}/video/b.mp4", photo_url: "https://example.sg/ben.webp")
      @store.put(ben.photo_key, byte_size: 10, content_type: "image/jpeg")
      @store.put(ben.video_key, byte_size: 10, content_type: "video/mp4")
      phone = give_phone(user)
      calendar = CalendarConnection.create!(user: user, google_account: "ben.ong@gmail.example", access_token: "at", refresh_token: "rt")
      CoachDayHours.create!(coach_profile: ben, on: Date.new(2026, 12, 1), lessons_seconds: [ 3600 ], travel_seconds: [ 0 ], free_seconds: [ 0 ], busy_seconds: [ 0 ])
      assert user.encrypted_password.present?

      close

      user.reload
      assert_equal [ now, now, nil ], [ user.closed_at, user.sign_ins_ended_at, user.switched_off_at ]
      assert Identity::Access.refused?(user)
      assert_not Identity::Access.bookable?(ben)
      # Sign-in tokens, and the phone's push token with them; the password; the calendar tokens.
      assert_empty AllowlistedJwt.where(user_id: user.id)
      assert_not PushDevice.exists?(phone.id)
      assert_nil user.encrypted_password
      assert_not CalendarConnection.exists?(calendar.id)
      # The totals of the hours read from the coach's own calendar (Joshua, Q60).
      assert_empty CoachDayHours.where(coach_profile: ben)
      # The profile picture and the showcase video, from the bucket too.
      assert_equal [ nil, nil, nil ], ben.reload.values_at(:photo_key, :video_key, :photo_url)
      assert_equal [ "coaches/#{ben.id}/photo/a.jpg", "coaches/#{ben.id}/video/b.mp4" ], @store.deleted
      # The name and email stay for the money records.
      assert_equal [ "Ben Ong", "new.coach@example.sg", nil ], user.values_at(:name, :email, :whatsapp_number)
    end

    test "money records, lessons and chats are all still there after closing" do
      taught = lesson("2026-12-01 10:00", status: "completed")
      earning = CoachEarning.create!(coach_profile: ben, lesson: taught, source: "lesson_charge", amount_cents: 7612, earned_at: t("2026-12-01 11:00"))
      paid = Withdrawal.create!(coach_profile: ben, amount_cents: 7612, requested_at: t("2026-12-05 10:00"), paid_on: Date.new(2026, 12, 6), status: "paid")
      earning.update!(withdrawal: paid)
      chat = Conversation.create!(coach_profile: ben, person: sarah)
      message = Chat::Post.new(chat, sender: sarah, as: "student", text: "See you Tuesday").call
      before = [ Lesson, CoachEarning, Withdrawal, Conversation, Message, CoachProfile, User, CoachStudent ].to_h { [ _1, _1.count ] }

      close

      assert_equal before, before.keys.to_h { [ _1, _1.count ] }
      assert_equal [ "completed", 7612, "paid", "See you Tuesday" ],
                   [ taught.reload.status, earning.reload.amount_cents, paid.reload.status, message.reload.body ]
      assert_equal "Ben Ong", taught.coach_profile.user.name
    end

    test "a second close is refused with the closed account's sentence, and changes nothing" do
      close
      travel_to now + 1.hour
      error = assert_raises(Identity::Access::Refused) { close }
      assert_equal "This account has been closed. Write to hello@hicoach.app if you have a question about it.", error.message
      assert_equal now, user.reload.closed_at
    end

    # --- What is deleted outside the database: the bucket's files and Google's access ----------------

    test "the bucket can't delete the files: the account is closed, nobody is shown them, each failure names its file, and the hourly sweep deletes them" do
      keys = [ "coaches/#{ben.id}/photo/a.jpg", "coaches/#{ben.id}/video/b.mp4" ]
      ben.update!(photo_key: keys.first, video_key: keys.last)
      @store.put(keys.first, byte_size: 10, content_type: "image/jpeg")
      @store.put(keys.last, byte_size: 10, content_type: "video/mp4")
      assert ben.photo_link && ben.video_link
      down = true
      delete = @store.method(:delete)
      @store.define_singleton_method(:delete) { |key| down ? raise(MediaStore::Unavailable, "bucket down") : delete.call(key) }

      reports = capture_error_reports(MediaStore::Unavailable) { close }

      assert_equal now, user.reload.closed_at
      assert_equal keys.map { { closed_account: "User #{user.id}", file: _1 } }, reports.map { _1.context.slice(:closed_account, :file) }
      # The keys are kept, so the files can be found and tried again; nobody is shown them meanwhile.
      assert_equal keys, ben.reload.values_at(:photo_key, :video_key)
      assert(keys.all? { @store.info(_1) })
      assert_equal [ nil, nil ], [ ben.photo_link, ben.video_link ]
      assert_nil Chat::StudentView.new(ben, sarah).coach_photo_url

      # An hour later the bucket is still down: told again, nothing forgotten.
      travel_to now + 1.hour
      assert_equal keys, capture_error_reports(MediaStore::Unavailable) { PackageCreditsJob.perform_now }.map { _1.context[:file] }
      assert_equal keys, ben.reload.values_at(:photo_key, :video_key)

      # The bucket is back: the next sweep deletes both files and forgets their keys.
      down = false
      travel_to now + 2.hours
      assert_no_error_reported { PackageCreditsJob.perform_now }
      assert_equal [ nil, nil ], ben.reload.values_at(:photo_key, :video_key)
      assert_equal keys, @store.deleted
      assert(keys.none? { @store.info(_1) })
    end

    test "Google breaks as the coach closes: the account is closed, the failure is reported, and no calendar token is kept" do
      calendar = CalendarConnection.create!(user: user, google_account: "ben.ong@gmail.example", access_token: "at", refresh_token: "rt")
      with_google_calendar do |google|
        google.define_singleton_method(:revoke) { |_token| raise "Google answered with something new" }

        reports = capture_error_reports(RuntimeError) { close }

        assert_equal now, user.reload.closed_at
        assert_equal [ { closed_account: "User #{user.id}", calendar: "Google" } ], reports.map { _1.context.slice(:closed_account, :calendar) }
        assert_not CalendarConnection.exists?(calendar.id)
      end
    end

    test "a photo the coach changed while closing was on its way is the one deleted, not left in the bucket with nothing pointing at it" do
      ben.update!(photo_key: "coaches/#{ben.id}/photo/old.jpg")
      loaded = closing(ben)
      @store.put("coaches/#{ben.id}/photo/new.jpg", byte_size: 10, content_type: "image/jpeg")
      CoachProfile.find(ben.id).update!(photo_key: "coaches/#{ben.id}/photo/new.jpg")

      loaded.close!("CLOSE")

      assert_nil @store.info("coaches/#{ben.id}/photo/new.jpg")
      assert_nil ben.reload.photo_key
    end

    # The server stopped after the account was closed and before anything outside was deleted.
    test "what a closing that was cut short left behind is deleted by the hourly sweep" do
      ben.update!(photo_key: "coaches/#{ben.id}/photo/a.jpg")
      @store.put(ben.photo_key, byte_size: 10, content_type: "image/jpeg")
      calendar = CalendarConnection.create!(user: user, google_account: "ben.ong@gmail.example", access_token: "at", refresh_token: "rt")
      user.update_columns(closed_at: now, sign_ins_ended_at: now)

      with_google_calendar do |google|
        PackageCreditsJob.perform_now

        assert_equal [ "rt" ], google.revoked
        assert_not CalendarConnection.exists?(calendar.id)
        assert_nil ben.reload.photo_key
        assert_equal [ "coaches/#{ben.id}/photo/a.jpg" ], @store.deleted
      end
    end

    # --- The wallet -----------------------------------------------------------------------------

    test "decided: a wallet above zero is paid on the next Sunday as usual, by the Sunday payouts staff approve" do
      with_payments do |fake|
        bank
        earn(7612, ended: "2026-12-09 19:00")

        close
        withdrawal = ben.withdrawals.sole
        assert_equal [ 7612, "requested", Date.new(2026, 12, 13), now ], withdrawal.values_at(:amount_cents, :status, :paid_on, :requested_at)
        assert_equal 0, Wallet.available_cents(ben, now)

        # Sun 13 Dec: the closed coach is on the list like any other, and the transfer goes to their bank.
        travel_to t("2026-12-13 10:00")
        StaffMember.create!(email: "nina@hicoach.app", user: users(:nina), approves_payouts: true)
        list = Payouts::List.new(now: Time.current)
        assert_includes list.ready.map(&:withdrawal), withdrawal
        payout = Payouts::Approve.new(staff: users(:nina), now: Time.current, only: withdrawal).call.sole
        SendPayoutJob.perform_now(payout.id)

        assert_equal [ { recipient_id: "ben_test", amount_cents: 7612 } ], fake.payouts.values.map { _1.slice(:recipient_id, :amount_cents) }
        assert_equal %w[sent sending], [ payout.reload.status, withdrawal.reload.status ]

        # Airwallex pays it: the withdrawal is paid, like any other coach's.
        fake.payout_becomes(payout.airwallex_id, "PAID")
        travel_to(t("2026-12-13 10:05")) { PayoutsJob.perform_now }
        assert_equal [ "paid", "paid", Date.new(2026, 12, 13) ], [ payout.reload.status, withdrawal.reload.status, withdrawal.paid_on ]
      end
    end

    test "a coach who closes with an empty wallet asks for no payout" do
      close
      assert_empty ben.withdrawals
    end

    test "money that reaches a closed coach's wallet later is asked to be paid the same way, every hour" do
      close
      late = earn(7612, ended: "2026-12-01 19:00", source: "chargeback_returned")
      mei_before = coach_profiles(:mei).withdrawals.count

      travel_to t("2026-12-14 09:09")
      PackageCreditsJob.perform_now

      withdrawal = ben.withdrawals.sole
      assert_equal [ 7612, Date.new(2026, 12, 20), withdrawal.id ], [ withdrawal.amount_cents, withdrawal.paid_on, late.reload.withdrawal_id ]
      assert_equal mei_before, coach_profiles(:mei).withdrawals.count, "an open coach asks for their own withdrawals"

      # Nothing new the next hour.
      travel_to t("2026-12-14 10:09")
      PackageCreditsJob.perform_now
      assert_equal 1, ben.withdrawals.count
    end

    def for_staff = CloseAccount.for_staff(now: Time.current).transform_values { |rows| rows.map { [ _1.coach, _1.cents, _1.line ] } }

    # An empty wallet needs no bank account to close. Money that arrives after has nowhere to go:
    # Ben can't sign in to add one.
    test "money that reaches a closed coach with no bank account is not passed over: the hourly run reports it and staff read it on their list" do
      with_payments do
        close
        travel_to now + 1.hour
        assert_no_error_reported { PackageCreditsJob.perform_now }
        assert_equal({ credit: [], unpaid: [] }, for_staff)

        earn(5000, ended: "2026-12-01 19:00", source: "chargeback_returned")
        reports = capture_error_reports(::Requests::Refused) { PackageCreditsJob.perform_now }

        assert_equal [ [ "bank_account_needed", { closed_coach: "CoachProfile #{ben.id}" } ] ],
                     reports.map { [ _1.error.code, _1.context.slice(:closed_coach) ] }
        assert_empty ben.withdrawals
        assert_equal [ [ ben, 5000, "This is in the wallet with no bank account to pay it to, and the coach can't sign in to add one." ] ],
                     for_staff[:unpaid]
      end
    end

    test "a closed coach's payout that is held back, or that the bank turned away, is on the staff's list until it is paid" do
      with_payments do
        bank
        earn(7612, ended: "2026-12-01 19:00")
        close
        withdrawal = ben.withdrawals.sole
        assert_equal({ credit: [], unpaid: [] }, for_staff)

        withdrawal.update!(held_at: now, held_reason: "Checking the bank account")
        assert_equal [ [ ben, 7612, "A payout is on hold. It is paid once it is released." ] ], for_staff[:unpaid]

        withdrawal.update!(held_at: nil, held_reason: nil, status: "failed")
        assert_equal [ [ ben, 7612, "The bank turned the payout away, and the coach can't sign in to correct the bank account." ] ], for_staff[:unpaid]

        withdrawal.update!(status: "paid")
        assert_equal({ credit: [], unpaid: [] }, for_staff)
      end
    end

    test "a closed coach whose withdrawal breaks is reported, and the next closed coach is still paid" do
      amy = make_coach("Amy Goh")
      close
      closing(amy, now: now).close!("CLOSE")
      earn(7612, ended: "2026-12-01 19:00", source: "chargeback_returned")
      taught = create_confirmed(learner: :sarah_koh, coach_profile: amy, starts_at: t("2026-12-01 10:00"), ends_at: t("2026-12-01 11:00"), status: "completed")
      CoachEarning.create!(coach_profile: amy, lesson: taught, source: "lesson_charge", amount_cents: 5000, earned_at: t("2026-12-01 11:00"))
      # The sweep takes the coaches in the order of their ids: the first one's withdrawal breaks.
      broken, paid = [ ben, amy ].sort_by(&:id)
      withdraw = Withdraw.method(:new)

      reports = Withdraw.stub(:new, ->(coach, **more) { coach.id == broken.id ? raise("the database hiccupped") : withdraw.call(coach, **more) }) do
        capture_error_reports(RuntimeError) { CloseAccount.sweep(now: now + 1.hour) }
      end

      assert_equal [ { closed_coach: "CoachProfile #{broken.id}" } ], reports.map { _1.context.slice(:closed_coach) }
      assert_equal [ 0, 1 ], [ broken, paid ].map { _1.withdrawals.count }
    end

    # Sarah paid for Ben's package as he closed: her bank took the money and its answer never reached
    # HiCoach, so Ben cancelled the link he thought nobody had bought, and closed. The hourly job
    # then learns of the payment and gives her the credit she paid for (Packages::Buy.settle).
    test "credit that reaches a student after closing: nothing is paid out, staff are told every hour, and removing the coach pays the student back" do
      with_payments do |fake|
        bank
        nina = users(:nina)
        StaffMember.create!(email: "nina@hicoach.app", user: nina, approves_payouts: true)
        package = Package.create!(coach_profile: ben, sport: sports(:tennis), hours: 10, price_cents: 95_500, payout: "upfront")
        link = PackageLink.create!(coach_profile: ben, package: package)
        intent_id = ::Packages::Buy.new(link, sarah, now: Time.current).start[:intent_id]
        fake.intent_becomes(intent_id, "SUCCEEDED")
        link.update!(cancelled_at: now)
        close
        assert_equal "Ben Ong's account is closed and no student has unused credit, so there is nobody to remove.",
                     assert_raises(Admin::Refused) { Admin::CoachRemovals.remove(ben.reload, reason: "Asked", by: nina, now: now) }.message

        # An hour later Sarah has her 10 hours, with a coach nobody can book. The money for them is in
        # Ben's wallet (paid upfront) and is not asked to be paid out.
        travel_to now + 1.hour
        reports = capture_error_reports(CloseAccount::CreditLeft) { PackageCreditsJob.perform_now }
        purchase = PackagePurchase.find_by!(intent_id: intent_id)
        assert_equal [ "paid", 600 ], [ purchase.status, CreditBatch.find_by!(package_purchase: purchase).left_minutes ]
        assert_equal [ { closed_coach: "CoachProfile #{ben.id}" } ], reports.map { _1.context.slice(:closed_coach) }
        assert_operator Wallet.available_cents(ben, Time.current), :>, 0
        assert_empty ben.withdrawals
        # Staff read it where they look every week, with what would go back.
        assert_equal({ credit: [ [ ben, purchase.coach_cents, "Sarah Koh has unused credit. Removing the coach pays back #{Copy.money(purchase.coach_cents)}." ] ], unpaid: [] },
                     for_staff)

        # Staff remove the coach: the account stays closed, and Sarah gets back what her credit is worth.
        assert_not Admin::CoachRemovals.nobody_to_remove?(ben.reload, now: Time.current)
        Admin::CoachRemovals.remove(ben.reload, reason: "Closed with a package paid for late", by: nina, now: Time.current)
        assert_equal [ now, nil ], user.reload.values_at(:closed_at, :switched_off_at)
        assert ben.reload.removed_at
        assert_equal [ purchase.coach_cents ], CardRefund.where(package_purchase: purchase).pluck(:amount_cents)
        assert_equal 0, CreditBatch.find_by!(package_purchase: purchase).left_minutes
        assert_equal 0, Wallet.available_cents(ben, Time.current)

        # The next hour: nothing to tell staff, and nothing to pay out.
        travel_to now + 2.hours
        assert_no_error_reported { PackageCreditsJob.perform_now }
        assert_empty ben.withdrawals
        assert_equal({ credit: [], unpaid: [] }, for_staff)
      end
    end

    test "credit with no payment behind it that a closed coach's student holds is on the staff's list, to settle by hand" do
      close
      give_credit(sarah, 120, coach_profile: ben, source: "decision")
      assert_equal [ [ ben, 0, "Sarah Koh has unused credit. It has no payment behind it, so nothing goes back for it: settle it by hand." ] ],
                   for_staff[:credit]
    end

    # Sarah's bank had taken her package's payment back, and with it her unused credit
    # (Packages::Chargeback), so nothing stopped Ben closing. HiCoach then wins the dispute.
    test "a package dispute won after closing gives the student her credit back: nothing is paid out and staff are told" do
      with_payments do |fake|
        bank
        package = Package.create!(coach_profile: ben, sport: sports(:tennis), hours: 10, price_cents: 95_500, payout: "upfront")
        link = PackageLink.create!(coach_profile: ben, package: package)
        run = ::Packages::Buy.new(link, sarah, now: Time.current)
        intent_id = run.start[:intent_id]
        fake.approve(intent_id)
        purchase = run.finish(intent_id)
        link.update!(cancelled_at: now)
        fake.dispute_becomes("dst_1", intent_id: intent_id, stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 95_500)
        Payments::Chargeback.new("dst_1", now: Time.current).call
        assert_equal [ 0, 0 ], [ purchase.credit_batch.reload.left_minutes, Wallet.available_cents(ben, Time.current) ]
        close

        travel_to now + 1.day
        fake.dispute_becomes("dst_1", intent_id: intent_id, stage: "CHARGEBACK", status: "WON", amount_cents: 95_500)
        Payments::Chargeback.new("dst_1", now: Time.current).call
        assert_equal 600, purchase.credit_batch.reload.left_minutes

        reports = capture_error_reports(CloseAccount::CreditLeft) { PackageCreditsJob.perform_now }
        assert_equal [ { closed_coach: "CoachProfile #{ben.id}" } ], reports.map { _1.context.slice(:closed_coach) }
        assert_equal purchase.coach_cents, Wallet.available_cents(ben, Time.current)
        assert_empty ben.withdrawals
        assert_not Admin::CoachRemovals.nobody_to_remove?(ben.reload, now: Time.current)
      end
    end

    # --- What closing leaves for the others -------------------------------------------------------

    test "decided: the chats stay to read only: the student still finds the chat, and nobody can write in it" do
      chat = Conversation.create!(coach_profile: ben, person: sarah)
      Chat::Post.new(chat, sender: sarah, as: "student", text: "See you Tuesday", now: now - 2.minutes).call
      Chat::Post.new(chat, sender: user, as: "coach", text: "See you then", now: now - 1.minute).call
      close

      # Listed on Messages and opened by the one who has the chat; nobody else finds the coach.
      assert_equal [ chat.id ], Student::App::ChatList.new(sarah, now: Time.current).call[:chats].map { _1[:id] }
      assert_equal ben, Chat::StudentChat.coach("ben-ong", reader: sarah)
      assert_nil Chat::StudentChat.coach("ben-ong", reader: users(:lisa))
      assert_nil Chat::StudentChat.coach("ben-ong")

      shown = Student::App::ChatScreen.new(ben.reload, sarah, now: Time.current).call
      assert_equal [ "See you Tuesday", "See you then" ], shown[:messages].map { _1[:text] }
      assert_equal [ false, "by_them", "Ben is no longer on HiCoach. You can still read this chat, but no new messages can be sent.", nil, nil ],
                   shown.values_at(:can_write, :blocked, :blocked_line, :whatsapp_url, :reply_line)
      assert_equal false, shown[:can_block], "nobody to block: the app's menu has no Block row"
      assert_equal false, shown[:can_book], "and nobody to book: the chat has no Book"

      refused = assert_raises(::Requests::Refused) { Chat::StudentChat.send!(ben, sarah, "Are you there?") }
      assert_equal "coach_off", refused.code
      assert_equal 2, chat.messages.count
    end

    test "a switched-off coach's chats stay hidden, as before: only closing leaves them to be read" do
      chat = Conversation.create!(coach_profile: ben, person: sarah)
      Chat::Post.new(chat, sender: sarah, as: "student", text: "See you Tuesday").call
      user.update_columns(switched_off_at: now)

      assert_empty Student::App::ChatList.new(sarah, now: Time.current).call[:chats]
      assert_nil Chat::StudentChat.coach("ben-ong", reader: sarah)
    end

    test "decided: the profile is hidden at once: not in Find a coach, not in favourites, not on a student's Home" do
      # A coach students can book: a sport with a rate, and weekly hours.
      amy = make_coach("Amy Goh")
      Favourite.create!(user: sarah, coach_profile: amy)
      CoachStudent.create!(coach_profile: amy, learner: learners(:sarah_koh), payer: sarah, joined_on: Date.new(2026, 12, 1))
      shown = -> { [ Explore::Listed.coaches(now: now), Favourites::For.coaches(sarah), Student::Agenda.new(sarah, now: now).coaches ].map { _1.include?(amy) } }
      assert_equal [ true, true, true ], shown.call

      closing(amy, now: now).close!("CLOSE")

      assert_equal [ false, false, false ], shown.call
      assert_raises(::Requests::Refused) { Identity::Access.check_coach!(amy.reload) }
    end

    test "a request that got past in the same second is closed free by the every-minute sweep, as for a switched-off account" do
      close
      asked = create_request(learner: :sarah_koh, coach_profile: ben, starts_at: t("2026-12-14 10:00"), ends_at: t("2026-12-14 11:00"))

      SwitchedOff.sweep(now: now + 1.minute)

      assert_equal [ "cancelled", "account_switched_off" ], [ asked.reload.status, asked.cancellation.reason ]
      assert_equal [ "lesson_cancelled_account_off" ], Notification.where(user: sarah, lesson: asked).pluck(:kind)
    end

    # --- The same rule at every door --------------------------------------------------------------

    test "a closed account is refused at sign-in with its own sentence, never the switched-off one" do
      close
      # The password is gone, so nothing matches it; Google, which HiCoach has checked, is told.
      assert_nil Identity::PasswordLogin.call(email: user.email, password: "correct-horse")
      error = assert_raises(Identity::Access::Refused) { Identity::Access.check!(user.reload) }
      assert_equal [ "account_switched_off", "This account has been closed. Write to hello@hicoach.app if you have a question about it." ],
                   [ error.code, error.message ]
    end

    test "staff can't switch a closed account on or off, or remove its coach while no student has credit" do
      close
      nina = users(:nina)
      StaffMember.create!(email: "nina@hicoach.app", user: nina, approves_payouts: true)
      said = "Ben Ong's account is closed, so it can't be switched off or on."

      assert_equal said, assert_raises(Admin::Refused) { Admin::AccountSwitches.on(user.reload, by: nina, now: now) }.message
      assert_equal said, assert_raises(Admin::Refused) { Admin::AccountSwitches.off(user.reload, reason: "Asked", by: nina, now: now) }.message
      assert_equal "Ben Ong's account is closed and no student has unused credit, so there is nobody to remove.",
                   assert_raises(Admin::Refused) { Admin::CoachRemovals.remove(ben.reload, reason: "Asked", by: nina, now: now) }.message
      assert_equal [ now, nil ], user.reload.values_at(:closed_at, :switched_off_at)
      assert_empty AccountSwitch.where(user: user)
    end
  end
end
