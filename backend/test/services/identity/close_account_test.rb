require "test_helper"

# One login, one closing (spec, "A student or parent who leaves", 10; Recommended: Claude's choice,
# 22 Dec 2026). Ben Ong is a coach who also takes lessons with Daniel, so his login has coach screens
# and student screens. Closing it from either side asks both sides, and closes the whole login once
# both are clear. Each side's own rules: test/services/coach/close_account_test.rb and
# test/services/student/close_account_test.rb. It is Sat 12 Dec 2026, 8:45 am.
module Identity
  class CloseAccountTest < ActiveJob::TestCase
    include ActionMailer::TestHelper

    def now = t("2026-12-12 08:45")
    def user = users(:new_coach)
    def ben = coach_profiles(:new_coach)
    def daniel = coach_profiles(:daniel)

    setup do
      travel_to now
      user.update!(roles: %w[coach student])
      @learner = Learner.create!(name: "Ben Ong", user: user)
    end

    def closing = CloseAccount.new(User.find(user.id), now: Time.current)
    def items = closing.call[:outstanding]&.fetch(:items) || []

    def lesson(coach, learner, payer, from)
      Lesson.create!(coach_profile: coach, sport: sports(:tennis), learner: learner, payer: payer, starts_at: t(from), ends_at: t(from) + 1.hour,
                     status: "confirmed", created_via: "student_booking", rate_cents: 8000, cancellation_window_hours: 24)
    end

    test "a login with both sides reads what closing does to each, the coach's first" do
      assert_equal [ "Your profile and booking page are hidden at once. Nobody can find you or book you.",
                     "Your students can still read their chats with you. Nobody can send new messages.",
                     "Your wallet is empty, so nothing is paid out.",
                     "You can no longer book lessons or buy packages, and coaches can no longer send you any.",
                     "Your coaches can still read their chats with you. Nobody can send new messages.",
                     "Reviews you wrote stay, without your name.",
                     "Requests still waiting for an answer, links sent to you and waiting-list places are cancelled. Nothing is charged.",
                     "Your photo, showcase video, WhatsApp number and password are deleted at once.",
                     "You are signed out on every phone and browser. This account can't be opened again.",
                     "To come back later, sign in with Google or Apple and the same email: you start a new account with nothing in it." ], closing.call.dig(:does, :lines)
      assert_equal "CLOSE", closing.call.dig(:confirm, :word)
    end

    test "someone on the staff list is told the admin panel closes to them too" do
      user.update!(email: "ben@hicoach.app")
      StaffMember.create!(email: user.email, user: user)
      assert_equal "You are on HiCoach's staff list: signing in to the admin panel starts a new account too.", closing.call.dig(:does, :lines).last
    end

    test "what is outstanding on both sides is listed together, each with the screens it is on, and nothing closes until both are clear" do
      teaching = lesson(ben, learners(:sarah_koh), users(:sarah_koh), "2026-12-14 10:00")
      taking = lesson(daniel, @learner, user, "2026-12-15 10:00")
      give_credit(user, 120)

      assert_equal [ { code: "lessons", line: "You have 1 lesson still to come.", where: "Coach screens: Schedule. Teach or cancel each one first.",
                       address: "/schedule" },
                     { code: "my_credit", line: "You still have 2 h of credit with Daniel Reyes.",
                       where: "Student screens: Use it first, or write to hello@hicoach.app. Closing gives nothing up and pays nothing back.", address: "/my/home" },
                     { code: "my_lessons", line: "1 lesson you booked is still to come.", where: "Student screens: Lessons. Take or cancel each one first.",
                       address: "/my/lessons" } ],
                   items
      assert_equal "close_outstanding", assert_raises(::Requests::Refused) { closing.close!("CLOSE") }.code

      # The coach's side is clear: the student's still stops it.
      teaching.update_columns(status: "cancelled")
      assert_equal %w[my_credit my_lessons], items.pluck(:code)
      assert_equal "close_outstanding", assert_raises(::Requests::Refused) { closing.close!("CLOSE") }.code
      assert_nil user.reload.closed_at

      # Both clear: one closing shuts the one login, coach and student.
      taking.update_columns(status: "cancelled")
      CreditBatch.where(payer: user).update_all(paid_back_minutes: 120)
      assert_empty items
      assert_equal({ notice: "Your HiCoach account is closed." }, closing.close!("CLOSE"))
      assert_equal now, user.reload.closed_at
      assert_not Access.bookable?(ben.reload)
      assert_raises(::Requests::Refused) { Access.check_people!(user) }
    end

    test "a coach who never used the student screens reads only the coach's words, with no screen names" do
      user.update!(roles: %w[coach])
      @learner.destroy!
      lesson(ben, learners(:sarah_koh), users(:sarah_koh), "2026-12-14 10:00")

      assert_equal [ "Schedule. Teach or cancel each one first." ], items.pluck(:where)
      assert_equal 6, closing.call.dig(:does, :lines).size
    end

    # Q82: one email, so that the person can tell HiCoach if it wasn't them.
    test "a person who closes their account gets one email that says so, and nothing after it" do
      booked = lesson(ben, learners(:sarah_koh), users(:sarah_koh), "2026-12-14 10:00")
      assert_no_enqueued_emails do
        [ "close it", "CLOSE" ].each { |typed| assert_raises(::Requests::Refused) { closing.close!(typed) } }
      end
      booked.update_columns(status: "cancelled")

      closing.close!("CLOSE")
      travel_to now + 3.hours # the mail server was away
      sent = capture_emails { perform_enqueued_jobs }
      assert_equal [ [ [ user.email ], "Your HiCoach account was closed" ] ], sent.map { [ _1.to, _1.subject ] }
      [ sent.sole.text_part, sent.sole.html_part ].each do |part|
        assert_includes CGI.unescapeHTML(ActionController::Base.helpers.strip_tags(part.body.to_s)).squish,
                        "Hi Ben, Your HiCoach account was closed on Sat 12 Dec, 8:45 am, Singapore time. If you closed it, there is nothing to do. " \
                        "If it wasn't you, tell us at once: write to hello@hicoach.app."
      end

      assert_no_emails do
        perform_enqueued_jobs do
          assert_raises(Access::Refused) { closing.close!("CLOSE") }
          CloseAccount.sweep(now: Time.current)
          CodeMailer.password_changed(user).deliver_later
        end
      end
    end

    test "nobody is emailed when closing fails halfway, nor at an address that can't be reached" do
      Access.stub(:shut!, ->(*, **) { raise "the database went away" }) do
        assert_no_enqueued_emails { assert_raises(RuntimeError) { closing.close!("CLOSE") } }
      end
      assert_nil user.reload.closed_at

      user.update!(email: "coach#{Emails::REVIEWERS}")
      assert_no_enqueued_emails { closing.close!("CLOSE") }
      assert user.reload.closed_at
    end

    test "a queue that can't take the email closes the account all the same" do
      AccountClosedMailer.stub(:closed, ->(*) { raise "no queue" }) do
        assert_error_reported(RuntimeError) { assert_equal CloseAccount::NOTICE, closing.close!("CLOSE")[:notice] }
      end
      assert user.reload.closed_at
    end

    test "closing a login with both sides removes the saved card too, and the hourly run tries again what Airwallex didn't answer" do
      card = give_card(user)
      with_payments do |fake|
        fake.down = true
        capture_error_reports(Payments::Unavailable) { closing.close!("CLOSE") }
        assert_equal [ now, "active" ], [ user.reload.closed_at, card.reload.status ]

        fake.down = false
        travel_to now + 1.hour
        PackageCreditsJob.perform_now
        assert_equal [ [ card.consent_id ], "disabled" ], [ fake.disabled, card.reload.status ]
      end
    end
  end
end
