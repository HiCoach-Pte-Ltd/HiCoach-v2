require "test_helper"

# A student or parent closes their own account (spec, "A student or parent who leaves", built
# 22 Dec 2026). Every rule here is Recommended: Claude's choice, 22 Dec 2026, on the side that moves
# no money: closing pays nothing back, gives nothing up and charges nobody.
#
# Sarah Koh is a student of Daniel's with nothing booked: only a weekly lesson she asked for on
# Thursday, which Daniel hasn't answered. It is Sat 12 Dec 2026, 8:45 am.
module Student
  class CloseAccountTest < ActiveJob::TestCase
    def now = t("2026-12-12 08:45")
    def sarah = users(:sarah_koh)
    def daniel = coach_profiles(:daniel)
    def mei = coach_profiles(:mei)
    def tennis = sports(:tennis)

    setup { travel_to now }

    # The closing is the login's (Identity::CloseAccount); these tests are of the student's side of it.
    def closing(user = sarah) = Identity::CloseAccount.new(User.find(user.id), now: Time.current)
    def screen(user = sarah) = closing(user).call
    def items(user = sarah) = screen(user)[:outstanding]&.fetch(:items) || []
    def codes(user = sarah) = items(user).map { _1[:code] }
    def item(code, user = sarah) = items(user).find { _1[:code] == code }&.values_at(:line, :where)
    # The app's screen the row opens, or nil for a row that is plain text.
    def address(code) = items.find { _1[:code] == code }.fetch(:address)
    def close(user = sarah, word = "CLOSE") = closing(user).close!(word)

    def assert_not_closed(user = sarah)
      error = assert_raises(::Requests::Refused) { close(user) }
      assert_equal [ "close_outstanding", 409, "Something is still outstanding, so your account can't be closed yet." ],
                   [ error.code, error.http_status, error.message ]
      assert_nil user.reload.closed_at
      assert_nil screen(user)[:confirm], "no word to type while something is outstanding"
    end

    def lesson(from, learner: :sarah_koh, **more) = create_confirmed(learner: learner, starts_at: t(from), ends_at: t(from) + 1.hour, **more)

    def make_class(by: daniel, **overrides)
      CoachSport.find_or_create_by!(coach_profile: by, sport: tennis) { _1.hourly_rate_cents = 8000 }
      params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre",
                 capacity: 4, min_students: 1, title: "Beginners' clinic",
                 rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 } } }.merge(overrides)
      GroupClasses::Create.new(by, ActionController::Parameters.new(params), now: Time.current).call
    end

    # Tom Lee and his daughter Ella, who has had one lesson with Daniel.
    def tom = @tom ||= User.create!(email: "tom.lee@example.sg", name: "Tom Lee", roles: %w[student parent])
    def ella = @ella ||= Children.add(tom, name: "Ella", birth_year: 2016, now: Time.current)
    def ella_played
      @ella_played ||= Lesson.create!(coach_profile: daniel, sport: tennis, learner: ella, payer: tom, starts_at: t("2026-12-01 10:00"),
                                      ends_at: t("2026-12-01 11:00"), status: "completed", created_via: "student_booking", rate_cents: 8000,
                                      cancellation_window_hours: 24)
    end

    # --- The screen -----------------------------------------------------------------------------

    test "money is owed back for a month of a class only while its refund hasn't gone through" do
      CoachSport.find_or_create_by!(coach_profile: daniel, sport: tennis) { _1.hourly_rate_cents = 8000 }
      asked = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang", capacity: 2, min_students: 1, title: "Clinic",
                repeats: true, rates: [ 1, 2 ].map { { students: _1, hourly_rate_cents: 6000 } } }
      weekly = GroupClasses::Create.new(daniel, ActionController::Parameters.new(asked), now: now).call.group_class_series
      month = ClassMonth.create!(group_class_series: weekly, learner: learners(:sarah_koh), payer: sarah, month: Date.new(2027, 1, 1),
                                 joining: false, value_cents: 18_000, amount_cents: 18_000, status: "paid", paid_at: now, intent_id: "int_m")
      owed = -> { Student::CloseAccount.to_be_paid(User.where(id: sarah.id)) }
      assert_empty owed.()
      refund = CardRefund.create!(class_month: month, amount_cents: 6000, status: "failed")
      assert_equal [ sarah.id ], owed.()
      refund.update!(status: "done", airwallex_id: "rfd_m")
      assert_empty owed.()
    end

    test "the screen names only what the login has: number, Google or Apple, password, calendar connection" do
      deleted = -> { closing.call.dig(:does, :lines).grep(/deleted at once/) }
      sarah.update!(whatsapp_number: nil)
      assert_nil sarah.encrypted_password
      assert_empty deleted.call
      sarah.update!(google_uid: "g-sarah", whatsapp_number: "+6591230009")
      CalendarConnection.create!(user: sarah, google_account: "sarah@gmail.example")
      assert_equal [ "Your WhatsApp number, Google or Apple sign-in and calendar connection are deleted at once." ], deleted.call
      sarah.update!(google_uid: nil, password: "correct-horse")
      assert_equal [ "Your WhatsApp number, password and calendar connection are deleted at once." ], deleted.call
    end

    test "with nothing outstanding the screen says what closing does, what is kept, and the word to type" do
      assert_equal(
        { title: "Close your account",
          does: { title: "What closing does",
                  lines: [ "You can no longer book lessons or buy packages, and coaches can no longer send you any.",
                           "Your coaches can still read their chats with you. Nobody can send new messages.",
                           "Reviews you wrote stay, without your name.",
                           "Requests still waiting for an answer, links sent to you and waiting-list places are cancelled. Nothing is charged.",
                           "Your WhatsApp number is deleted at once.",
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

    test "the screen names the saved card that is removed, a package that stops renewing, and what happens to children's profiles" do
      give_card(sarah)
      PackagePurchase.create!(package: Package.create!(coach_profile: daniel, sport: tennis, hours: 10, price_cents: 95_500), coach_profile: daniel,
                              sport: tennis, payer: sarah, hours: 10, price_cents: 95_500, expiry_weeks: 52, payout: "per_lesson", auto_renew: true,
                              status: "paid", paid_at: now - 30.days, charged_cents: 95_500)
      assert_equal [ "Your packages stop renewing by themselves.",
                     "Your saved card, Visa ending 4242, is removed. The records of your payments stay." ], screen.dig(:does, :lines)[4, 2]

      ella
      assert_includes screen(tom).dig(:does, :lines),
                      "Your children's names stay with the records of their lessons. A child with another parent linked stays on " \
                      "that parent's account. Nobody can open the profile of a child without one, and that child's birth year is deleted."
    end

    # --- What stops a student or parent closing -------------------------------------------------

    test "unused package credit stops closing, and says how much with which coach and how to ask for money back" do
      give_credit(sarah, 180)
      give_credit(sarah, 60, coach_profile: mei)
      assert_equal [ "You still have 3 h of credit with Daniel Reyes and 1 h of credit with Mei Tan.",
                     "Use it first, or write to hello@hicoach.app. Closing gives nothing up and pays nothing back." ], item("my_credit")
      assert_equal "/my/home", address("my_credit")
      assert_equal %w[my_credit], codes
      assert_not_closed
      assert_equal [ 60, 180 ], CreditBatch.where(payer: sarah).map(&:left_minutes).sort, "nothing is given up or paid back"
    end

    # Closing cancels the request, which gives the hour back to an account nobody can book with.
    test "credit kept for a request the coach hasn't answered stops closing too" do
      give_credit(sarah, 60)
      asked = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"), status: "waiting_for_coach")
      assert_equal 60, asked.reload.reserved_credit_minutes
      assert_equal [ "1 h of credit is kept for the lesson you asked Daniel Reyes for on Wed 16 Dec, 10:00 am.",
                     "Take the request back, then use the credit or write to hello@hicoach.app. Closing gives nothing up and pays nothing back." ],
                   item("my_kept_credit")
      assert_equal [ %w[my_kept_credit], "/my/lessons/#{asked.id}" ], [ codes, address("my_kept_credit") ]
      assert_not_closed
      Requests::TakeBack.new(sarah, asked, now: Time.current).call
      assert_equal "You still have 1 h of credit with Daniel Reyes.", item("my_credit").first, "the hour is back, to be used"
      assert_equal %w[my_credit], codes
    end

    test "credit left and credit kept for a request are told apart" do
      give_credit(sarah, 90)
      create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"), status: "waiting_for_coach")
      assert_equal [ "You still have 30 min of credit with Daniel Reyes.", "1 h of credit is kept for the lesson you asked Daniel Reyes for on Wed 16 Dec, 10:00 am." ],
                   items.map { _1[:line] }
    end

    # The bank took back what she paid for the package, for good: once the request is taken back that hour is gone too.
    test "credit kept from a package the bank took back never comes back: taking the request back lets her close" do
      with_payments do |airwallex|
        give_card(sarah)
        package = Package.create!(coach_profile: daniel, sport: tennis, hours: 2, price_cents: 16_000)
        Packages::Buy.new(PackageLink.create!(coach_profile: daniel, package: package), sarah, now: Time.current).call
        asked = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"), status: "waiting_for_coach")
        airwallex.dispute_becomes("d", intent_id: package.package_purchases.sole.intent_id, stage: "CHARGEBACK", status: "LOST", amount_cents: 16_000)
        Payments::Chargeback.new("d", now: Time.current).call
        assert_equal [ [ "1 h of credit is kept for the lesson you asked Daniel Reyes for on Wed 16 Dec, 10:00 am. " \
                         "It doesn't come back to you, because your bank took back what you paid for it.",
                         "Take the request back. This credit then no longer stops you from closing." ], %w[my_kept_credit] ], [ item("my_kept_credit"), codes ]
        assert_not_closed
        Requests::TakeBack.new(sarah, asked, now: Time.current).call
        assert_empty codes
        close
        assert sarah.reload.closed_at
      end
    end

    # A dispute of part of the payment takes no credit (Packages::Chargeback), so it does come back.
    test "credit kept from a package the bank took back in part is hers to use once the request is taken back" do
      with_payments do |airwallex|
        give_card(sarah)
        package = Package.create!(coach_profile: daniel, sport: tennis, hours: 2, price_cents: 16_000)
        Packages::Buy.new(PackageLink.create!(coach_profile: daniel, package: package), sarah, now: Time.current).call
        asked = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 12:00"), status: "waiting_for_coach")
        airwallex.dispute_becomes("d", intent_id: package.package_purchases.sole.intent_id, stage: "CHARGEBACK", status: "LOST", amount_cents: 3_000)
        Payments::Chargeback.new("d", now: Time.current).call
        assert_equal [ "2 h of credit is kept for the lesson you asked Daniel Reyes for on Wed 16 Dec, 10:00 am.",
                       "Take the request back, then use the credit or write to hello@hicoach.app. Closing gives nothing up and pays nothing back." ],
                     item("my_kept_credit")
        Requests::TakeBack.new(sarah, asked, now: Time.current).call
        assert_equal "You still have 2 h of credit with Daniel Reyes.", item("my_credit").first
      end
    end

    test "credit with no price, given back by a coach or by HiCoach, stops closing the same way" do
      give_credit(sarah, 60, source: "weather")
      assert_equal "You still have 1 h of credit with Daniel Reyes.", item("my_credit").first
      assert_not_closed
    end

    test "credit that is used up, past its last day or paid back as money is not outstanding" do
      give_credit(sarah, 60, expires_on: Date.new(2026, 12, 11))
      give_credit(sarah, 60, paid_back_minutes: 60)
      assert_empty codes
    end

    test "a lesson still to come stops closing, and one under way does too" do
      lesson("2026-12-14 10:00")
      lesson("2026-12-12 08:00")
      assert_equal [ "2 lessons you booked are still to come.", "Lessons. Take or cancel each one first." ], item("my_lessons")
      assert_equal "/my/lessons", address("my_lessons")
      assert_equal %w[my_lessons], codes
      assert_not_closed
    end

    test "a child's lesson the parent pays for stops closing; one another parent booked and pays for doesn't" do
      ella
      may = User.create!(email: "may.lee@example.sg", name: "May Lee", roles: %w[student parent])
      GuardianLink.create!(parent: may, learner: ella, invited_by: tom)
      theirs = Lesson.create!(coach_profile: daniel, sport: tennis, learner: ella, payer: may, starts_at: t("2026-12-15 10:00"),
                              ends_at: t("2026-12-15 11:00"), status: "confirmed", created_via: "student_booking", rate_cents: 8000,
                              cancellation_window_hours: 24)
      assert_empty codes(tom), "whoever books pays: May's booking is May's"
      assert_equal %w[my_lessons], codes(may)

      theirs.update!(payer: tom)
      assert_equal [ "1 lesson you booked is still to come.", "Lessons. Take or cancel each one first." ], item("my_lessons", tom)
      assert_not_closed(tom)
    end

    test "a weekly lesson still running stops closing" do
      RecurringSeries.create!(coach_profile: daniel, sport: tennis, learner: learners(:sarah_koh), payer: sarah, weekday: 2,
                              start_minute: 1140, duration_minutes: 60, starts_on: Date.new(2026, 12, 15), status: "active", rate_cents: 8000)
      assert_equal [ "1 weekly lesson you booked is still running.", "Lessons. End each weekly lesson first." ], item("my_weekly")
      assert_equal "/my/lessons", address("my_weekly")
      assert_equal %w[my_weekly], codes
      assert_not_closed
    end

    test "a place in a group class still to come stops closing" do
      GroupClasses::Join.new(make_class, sarah, now: Time.current, myself: true).call
      assert_equal [ "You have a place in a group class still to come, or in a weekly class.", "Lessons. Give up each place first." ], item("my_classes")
      assert_equal "/my/lessons", address("my_classes")
      assert_equal %w[my_classes], codes
      assert_not_closed
    end

    test "where cards are charged, a lesson that ended and isn't charged yet stops closing" do
      # Three days ago, so the 48 hours to report a problem are over.
      lesson("2026-12-09 07:00")
      assert_empty codes, "where payments are off nothing is ever charged, so nothing waits"

      with_payments do
        assert_equal [ "A lesson or class you booked that ended, or was cancelled late, is still being charged.",
                       "Nothing to do. This takes a few minutes, or longer while a report about it waits. Then try again." ], item("my_settling")
        assert_nil address("my_settling")
        assert_equal %w[my_settling], codes
        assert_not_closed
      end
    end

    # Sarah has a place in Daniel's class at 6 pm today at S$60, and gives it up nine hours before.
    def left_late(group_class = make_class(starts_at: "2026-12-12T18:00:00+08:00", min_students: 1))
      GroupClasses::Join.new(group_class, sarah, now: Time.current, myself: true).call
      GroupClasses::Leave.new(group_class.reload, sarah, learner_id: learners(:sarah_koh).id, scope: "this_class", now: Time.current).call
      group_class.reload
    end

    test "a place given up late stops closing until the class has ended and the place is charged" do
      give_card(sarah)
      with_payments do |fake|
        group_class = left_late
        assert_equal 6000, group_class.places.sole.late_charge_cents
        assert_equal [ "You gave up a place in a group class late, so it is charged when the class ends.",
                       "Nothing to do. You can close your account after the class on Sat 12 Dec, 7:00 pm has been charged." ], item("my_late_places")
        assert_nil address("my_late_places")
        assert_not_closed

        travel_to t("2026-12-12 19:01")
        assert_includes codes, "my_settling"
        ClassPaymentsJob.perform_now
        assert_equal [ 6000 ], fake.captured.map(&:last)
        assert_equal %w[my_pending], codes
        travel_to t("2026-12-14 19:01")
        assert_empty codes
      end
    end

    test "a class she started and cancelled late stops closing until it is charged" do
      give_card(sarah)
      with_payments do |fake|
        group_class = left_late
        group_class.update!(status: "cancelled", cancelled_reason: "starter")
        assert_equal %w[my_settling], codes
        assert_not_closed

        ClassPaymentsJob.perform_now
        assert_equal [ 6000 ], fake.captured.map(&:last)
        assert_empty codes
      end
    end

    test "a coach who didn't show up can still disagree for 48 hours, so closing waits for that too" do
      missed = lesson("2026-12-11 07:00")
      missed.update!(status: "cancelled")
      Cancellation.create!(lesson: missed, cancelled_by: sarah, reason: "coach_no_show", inside_window: false, cancelled_at: t("2026-12-11 23:59"))
      assert_equal %w[my_pending], codes
      travel_to t("2026-12-13 08:00")
      assert_empty codes
    end

    test "a report still waiting for the coach's answer stops closing" do
      rained = lesson("2026-12-09 07:00")
      StudentWeatherReport.create!(lesson: rained, reported_by: sarah, reported_at: t("2026-12-09 07:20"), status: "waiting")
      assert_equal [ "A report you sent about a lesson is waiting for the coach's answer.", "You can close once it has been answered." ], item("my_reports")
      assert_nil address("my_reports")
      assert_not_closed
    end

    test "a lesson HiCoach is still deciding about stops closing" do
      taught = lesson("2026-12-01 10:00", status: "completed")
      Disagreement.create!(lesson: taught, opened_by: sarah, side: "student", opened_at: now, reason: "The coach left early")
      assert_equal [ "HiCoach is still deciding about 1 lesson you booked.", "You can close once HiCoach has decided." ], item("my_deciding")
      assert_nil address("my_deciding")
      assert_equal %w[my_deciding], codes
      assert_not_closed
    end

    test "money still owed stops closing, and says how much and where it is paid" do
      unpaid = lesson("2026-12-01 10:00", status: "completed")
      UnpaidCharge.create!(lesson: unpaid, payer: sarah, amount_cents: 8000, reason: "issuer_declined")
      assert_equal [ "You still owe S$80.", "Account, Your card. It says what the money is for and how to pay it." ], item("my_owed")
      assert_equal "/my/account/card", address("my_owed")
      assert_equal %w[my_owed], codes
      assert_not_closed
    end

    test "a payment the student disputed with their bank stops closing until the bank has decided" do
      paid = lesson("2026-12-01 10:00", status: "completed")
      payment = CardPayment.create!(lesson: paid, payer: sarah, payment_card: give_card(sarah, status: "replaced"), status: "charged",
                                    amount_cents: 8000, charged_cents: 8000, intent_id: "int_1")
      dispute = CardDispute.create!(card_payment: payment, airwallex_id: "dst_1", stage: "CHARGEBACK", status: "REQUIRES_RESPONSE",
                                    amount_cents: 8000, reason: "PRODUCT_NOT_RECEIVED", opened_at: now)
      assert_equal [ "Your bank is still looking at a payment you disputed.", "You can close once the bank has decided." ], item("my_disputes")
      assert_nil address("my_disputes")
      assert_equal %w[my_disputes], codes
      assert_not_closed
      dispute.update!(stage: "RFI", status: "EXPIRED")
      assert_equal %w[my_disputes], codes
      # Staff ended it by hand.
      dispute.update!(ended_as: "RFI EXPIRED")
      assert_empty codes
      dispute.update!(stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", ended_as: nil)

      dispute.update!(status: CardDispute::ENDED_STATUSES.first)
      assert_empty codes
    end

    test "a lesson that ended less than 48 hours ago stops closing, until the time to report a problem with it is over" do
      taught = lesson("2026-12-12 07:00", status: "completed")
      assert Disagreements.open?(taught, side: "student", now: Time.current)
      assert_equal [ "A lesson or class you booked ended less than 48 hours ago.",
                     "You have 48 hours after a lesson to report a problem with it. You can close your account after Mon 14 Dec, 8:00 am." ],
                   item("my_pending")
      assert_nil address("my_pending")
      assert_equal %w[my_pending], codes
      assert_not_closed

      travel_to t("2026-12-14 08:00")
      assert_empty codes
      close
      assert sarah.reload.closed_at
    end

    # --- Closing --------------------------------------------------------------------------------

    test "the word must be typed: anything else closes nothing" do
      [ "", "close it", nil, "DELETE" ].each do |typed|
        error = assert_raises(::Requests::Refused) { close(sarah, typed) }
        assert_equal [ "close_word", 422, "Type CLOSE to close your account." ], [ error.code, error.http_status, error.message ]
      end
      assert_nil sarah.reload.closed_at

      assert_equal({ notice: "Your HiCoach account is closed." }, close(sarah, " close "))
      assert_equal now, sarah.reload.closed_at
    end

    test "closing shuts the account by the one rule, ends every sign-in, and deletes the password, the phones and the calendar connection" do
      sarah.update!(password: "correct-horse")
      phone = give_phone(sarah)
      calendar = CalendarConnection.create!(user: sarah, google_account: "sarah.koh@gmail.example", access_token: "at", refresh_token: "rt")

      close

      user = sarah.reload
      assert_equal [ now, now, nil ], [ user.closed_at, user.sign_ins_ended_at, user.switched_off_at ]
      assert Identity::Access.refused?(user)
      assert_empty AllowlistedJwt.where(user_id: user.id)
      assert_not PushDevice.exists?(phone.id)
      assert_nil user.encrypted_password
      assert_not CalendarConnection.exists?(calendar.id)
      # The name and email stay for the money records.
      assert_equal [ "Sarah Koh", "sarah.koh@example.sg", nil ], user.values_at(:name, :email, :whatsapp_number)
      assert Learner.exists?(learners(:sarah_koh).id)
    end

    test "the Google and Apple ids go too, also for someone who closed before, and the same Google or Apple account starts a new one" do
      ids = { google_uid: "g-1", apple_uid: "a-1", v1_google_uid: "g-1", v1_apple_uid: "a-1" }
      sarah.update!(ids)
      close
      assert_equal [ nil ] * 4, sarah.reload.values_at(*ids.keys)
      [ -> { Identity::SocialLogin.google({ uid: "g-1", email: sarah.email, name: "Sarah" }) },
        -> { Identity::SocialLogin.apple({ uid: "a-1", email: sarah.email }, name: "Sarah") } ].each do |sign_in|
        assert_raises(Identity::SocialLogin::AdultNeeded, &sign_in)
      end

      sarah.update_columns(ids.merge(whatsapp_number: "+6591230009"))
      users(:marcus).update_columns(google_uid: "g-2")
      Identity::CloseAccount.sweep(now: now)
      assert_equal [ nil ] * 5, sarah.reload.values_at(*ids.keys, :whatsapp_number)
      assert_equal "g-2", users(:marcus).reload.google_uid
    end

    test "closing deletes the ids of an account staff had switched off too, and it stays refused" do
      sarah.update_columns(google_uid: "g-1", switched_off_at: now - 3.years, closed_at: now)
      Identity::CloseAccount.sweep(now: now)
      assert_nil sarah.reload.google_uid
      refused = assert_raises(Identity::Access::Refused) { Identity::SocialLogin.google({ uid: "g-1", email: sarah.email, name: "Sarah" }, adult: true) }
      assert_equal Identity::Access::CLOSED, refused.message
    end

    test "while HiCoach still has money to give back, the WhatsApp number stays, the screen says so, and it goes once that is settled" do
      gone = "Your Google or Apple sign-in is deleted at once."
      stays = "HiCoach still has money to give back to you. Your WhatsApp number stays until that is done, and is then deleted."
      number = "+6591230009"
      paid = CardPayment.create!(lesson: lesson("2026-12-01 10:00", status: "completed"), payer: sarah, payment_card: give_card(sarah), amount_cents: 8000, charged_cents: 8000,
                                 status: "charged", intent_id: "int_back")
      sarah.update!(whatsapp_number: number, google_uid: "g-sarah")
      back = CardRefund.create!(card_payment: paid, amount_cents: 8000, status: "failed", failure_reason: "The card is closed")
      assert_equal [ gone, stays ], screen[:does][:lines].last(4).first(2)

      close
      Identity::CloseAccount.sweep(now: now)
      assert_equal number, sarah.reload.whatsapp_number

      back.update!(settled_at: now, settled_by: users(:nina), settled_note: "Paid by PayNow")
      left = LeftOverPayment.create!(card_payment: paid, amount_cents: 1000, why: LeftOverPayment::DISTANCE)
      Identity::CloseAccount.sweep(now: now)
      assert_equal number, sarah.reload.whatsapp_number

      left.update!(settled_at: now)
      Identity::CloseAccount.sweep(now: now)
      assert_nil sarah.reload.whatsapp_number
    end

    test "a closed account is refused at sign-in with the closed account's sentence, and a second close changes nothing" do
      sarah.update!(password: "correct-horse")
      close

      assert_nil Identity::PasswordLogin.call(email: sarah.email, password: "correct-horse")
      error = assert_raises(Identity::Access::Refused) { Identity::Access.check!(sarah.reload) }
      assert_equal "This account has been closed. Write to hello@hicoach.app if you have a question about it.", error.message

      travel_to now + 1.hour
      again = assert_raises(Identity::Access::Refused) { close }
      assert_equal error.message, again.message
      assert_equal now, sarah.reload.closed_at
    end

    test "lessons, payments and chats are all still there after closing" do
      taught = lesson("2026-12-01 10:00", status: "completed")
      payment = CardPayment.create!(lesson: taught, payer: sarah, payment_card: give_card(sarah), status: "charged", amount_cents: 8000,
                                    charged_cents: 8000, intent_id: "int_1")
      chat = Conversation.create!(coach_profile: daniel, person: sarah)
      message = Chat::Post.new(chat, sender: sarah, as: "student", text: "See you Tuesday").call
      before = [ Lesson, CardPayment, PaymentCard, Conversation, Message, Learner, User, CoachStudent ].to_h { [ _1, _1.count ] }

      with_payments { close }

      assert_equal before, before.keys.to_h { [ _1, _1.count ] }
      assert_equal [ "completed", "charged", "See you Tuesday", "Sarah Koh" ],
                   [ taught.reload.status, payment.reload.status, message.reload.body, taught.payer.name ]
    end

    # --- The saved card -------------------------------------------------------------------------

    test "the saved card is removed at Airwallex, and its row stays as the record its payments point at" do
      card = give_card(sarah)
      with_payments do |fake|
        close
        assert_equal [ card.consent_id ], fake.disabled
      end
      assert_equal [ "disabled", now ], card.reload.values_at(:status, :replaced_at)
      assert_empty sarah.payment_cards.active
      assert_empty CloseAccount.for_staff(now: Time.current)
    end

    test "a card she had replaced, whose permission Airwallex may still keep, is removed too" do
      old = give_card(sarah)
      old.update!(status: "replaced", replaced_at: t("2026-12-01 09:00"))
      with_payments do |fake|
        close
        assert_equal [ old.consent_id ], fake.disabled
      end
      assert_equal [ "disabled", t("2026-12-01 09:00") ], old.reload.values_at(:status, :replaced_at)
    end

    test "Airwallex doesn't answer: the account is closed all the same, staff read it, and the hourly run removes the card" do
      card = give_card(sarah)
      with_payments do |fake|
        fake.down = true
        reports = capture_error_reports(Payments::Unavailable) { close }

        assert_equal now, sarah.reload.closed_at
        assert_equal [ { closed_account: "User #{sarah.id}", card: card.id }, { closed_account: "User #{sarah.id}", card: "permissions HiCoach doesn't know" } ], reports.map { _1.context.slice(:closed_account, :card) }
        assert_equal "active", card.reload.status
        assert_equal [ [ sarah, "The saved card (Visa ending 4242) isn't removed at Airwallex yet. HiCoach tries again every hour, and never charges it." ] ],
                     CloseAccount.for_staff(now: Time.current).map { [ _1.user, _1.line ] }
        assert_raises(Payments::AccountOff) { Identity::Access.check_payer!(sarah) }

        # An hour later Airwallex is still down: told again, nothing forgotten.
        travel_to now + 1.hour
        assert_equal [ card.id, "permissions HiCoach doesn't know" ], capture_error_reports(Payments::Unavailable) { PackageCreditsJob.perform_now }.map { _1.context[:card] }
        assert_equal "active", card.reload.status

        fake.down = false
        travel_to now + 2.hours
        assert_no_error_reported { PackageCreditsJob.perform_now }
        assert_equal [ card.consent_id ], fake.disabled
        assert_equal "disabled", card.reload.status
        assert_empty CloseAccount.for_staff(now: Time.current)
      end
    end

    # Sarah's card passed its check in Airwallex's form, and HiCoach never got the answer. Returns the permission.
    def lost_card(fake, **card) = fake.complete_setup(Payments::StartCard.new(sarah.reload).call[:intent_id], **card)

    test "a permission HiCoach never heard of is ended too, and nobody else's is" do
      with_payments do |fake|
        lost = [ lost_card(fake), lost_card(fake, last4: "5454") ]
        never_finished = lost_card(fake, status: "REQUIRES_CUSTOMER_ACTION")
        others = fake.complete_setup(Payments::StartCard.new(users(:marcus)).call[:intent_id])
        close
        assert_equal lost.sort, fake.disabled.sort
        assert_equal %w[REQUIRES_CUSTOMER_ACTION VERIFIED], [ never_finished, others ].map { fake.consent(_1).status }
        assert_empty CloseAccount.for_staff(now: Time.current)
      end
    end

    test "Airwallex can't be asked about them: staff read it, and the hourly run ends them" do
      with_payments do |fake|
        lost = lost_card(fake)
        fake.down = true
        capture_error_reports(Payments::Unavailable) { close }
        assert_equal [ "Airwallex couldn't be asked yet whether it still has a card of theirs. HiCoach tries again every hour, and never charges it." ],
                     CloseAccount.for_staff(now: Time.current).map(&:line)

        fake.down = false
        travel_to now + 1.hour
        assert_no_error_reported { PackageCreditsJob.perform_now }
        assert_equal [ lost ], fake.disabled
        assert_empty CloseAccount.for_staff(now: Time.current)
      end
    end

    test "a card form still open at the closing and finished after it: ended within 2 hours, then Airwallex isn't asked again" do
      with_payments do |fake|
        intent = Payments::StartCard.new(sarah).call[:intent_id]
        close
        late = fake.complete_setup(intent)
        travel_to now + 2.hours
        PackageCreditsJob.perform_now
        assert_equal [ late ], fake.disabled

        fake.define_singleton_method(:consents) { |_| raise "asked again" }
        travel_to now + 3.hours
        assert_no_error_reported { PackageCreditsJob.perform_now }
      end
    end

    # --- A package payment she hadn't finished ---------------------------------------------------

    def package_link
      @package_link ||= PackageLink.create!(coach_profile: daniel,
                                            package: Package.create!(coach_profile: daniel, sport: tennis, hours: 10, price_cents: 95_500))
    end

    def ten_off = @ten_off ||= PromoCode.create!(code: "TENOFF", coach_profile: daniel, packages: true, weekly_weeks: 1, percent_off: 10)
    def buying = Packages::Buy.new(package_link.reload, sarah, now: Time.current, promo_code: ten_off.code)

    test "a package payment her bank approved and HiCoach hasn't taken is given up: the hold is let go and the code's use comes back" do
      with_payments do |fake|
        intent_id = buying.start[:intent_id]
        fake.approve(intent_id)
        assert_equal 1, ten_off.uses.counted.count

        assert_includes screen[:does][:lines], "A package payment you haven't finished is given up. Nothing is taken from your card."
        assert_empty codes, "it doesn't stop her closing"
        assert_no_error_reported { close }

        assert_equal [ intent_id ], fake.released
        assert_empty fake.captured
        assert_equal "failed", PackagePurchase.sole.status
        assert_empty CreditBatch.where(payer: sarah)
        assert_empty ten_off.uses.counted
      end
    end

    test "a form she opened and left, and a try waiting for her bank, are given up at once and not after 2 days" do
      give_card(sarah)
      with_payments do |fake|
        fake.needs_action = true
        assert_equal "package_needs_approval", assert_raises(::Requests::Refused) { buying.call }.code
        waiting = PackagePurchase.sole
        assert_equal [ "failed", "needs_approval", 1 ], [ waiting.status, waiting.failure_code, ten_off.uses.counted.count ]
        fake.needs_action = false
        other = PackageLink.create!(coach_profile: mei, package: Package.create!(coach_profile: mei, sport: tennis, hours: 5, price_cents: 50_000))
        left_open = Packages::Buy.new(other, sarah, now: Time.current).start[:intent_id]

        close

        assert_empty ten_off.uses.counted
        assert_equal [ %w[failed abandoned] ], PackagePurchase.where(intent_id: left_open).pluck(:status, :failure_code)
        assert_includes fake.released, left_open
        assert_empty fake.captured
        assert_empty CreditBatch.where(payer: sarah)
      end
    end

    test "money her bank had already paid as she closed still gives its credit, and staff read that she holds it" do
      with_payments do |fake|
        intent_id = buying.start[:intent_id]
        fake.approve(intent_id)
        fake.intent_becomes(intent_id, "SUCCEEDED")

        close

        assert_equal now, sarah.reload.closed_at
        assert_equal [ 600 ], CreditBatch.where(payer: sarah).map(&:left_minutes)
        assert_equal [ "Unused: 10 h of credit with Daniel Reyes. It can't be booked with, and nothing pays it back by itself: settle it by hand." ],
                     CloseAccount.for_staff(now: Time.current).map(&:line)
      end
    end

    test "Airwallex doesn't answer about an unfinished package payment: she is closed, and the hourly run lets the hold go" do
      with_payments do |fake|
        intent_id = buying.start[:intent_id]
        fake.approve(intent_id)
        fake.down = true
        reports = capture_error_reports(Payments::Unavailable) { close }

        assert_equal now, sarah.reload.closed_at
        assert_equal [ { closed_account: "User #{sarah.id}", package: "unfinished payment" }, { closed_account: "User #{sarah.id}" } ],
                     reports.map { _1.context.slice(:closed_account, :package) }
        assert_empty fake.released

        fake.down = false
        travel_to now + 1.hour
        PackageCreditsJob.perform_now
        assert_equal [ intent_id ], fake.released
        assert_empty fake.captured
        assert_empty CreditBatch.where(payer: sarah)
        assert_empty ten_off.uses.counted
      end
    end

    # --- What closing closes, free --------------------------------------------------------------

    test "requests still waiting, links, a waiting-list place and a renewing package are closed, and nobody is charged" do
      give_card(sarah)
      weekly = recurring_series(:sarah_koh_wednesdays)
      asked = create_request(learner: :sarah_koh, starts_at: t("2026-12-14 10:00"), ends_at: t("2026-12-14 11:00"))
      sent = lesson("2026-12-15 10:00", status: "waiting_for_student", created_via: "payment_link")
      LessonLink.create!(coach_profile: daniel, lesson: sent, for_child: false, place_chosen_by: "coach")
      package = Package.create!(coach_profile: daniel, sport: tennis, hours: 10, price_cents: 95_500)
      for_her = PackageLink.create!(coach_profile: daniel, package: package, payer: sarah)
      for_all = PackageLink.create!(coach_profile: daniel, package: package)
      renewing = PackagePurchase.create!(package: package, coach_profile: daniel, sport: tennis, payer: sarah, hours: 10, price_cents: 95_500,
                                         expiry_weeks: 52, payout: "per_lesson", auto_renew: true)
      wait = GroupClassWait.create!(group_class: make_class(by: mei, starts_at: "2026-12-22T08:00:00+08:00"), learner: learners(:sarah_koh), payer: sarah)
      assert_empty codes, "none of these stops closing"

      with_payments do |fake|
        close
        assert_empty fake.held
        assert_empty fake.captured
      end

      assert_equal %w[cancelled cancelled cancelled left], [ weekly, asked, sent, wait ].map { _1.reload.status }
      assert_equal [ "account_switched_off" ] * 2, [ asked, sent ].map { _1.cancellation.reason }
      assert_equal [ now, nil ], [ for_her, for_all ].map { _1.reload.cancelled_at }
      assert_not renewing.reload.auto_renew
      assert_empty UnpaidCharge.where(payer: sarah)
      assert_empty CardPayment.where(payer: sarah)
      # The coach is told what HiCoach cancelled; the person who left is told nothing.
      assert_equal [ users(:daniel) ], Notification.where(kind: SwitchedOff::NOTICE).map(&:user).uniq
      assert_empty Notification.where(user: sarah)
    end

    # --- Children -------------------------------------------------------------------------------

    test "a parent closes one login: the child's profile and lessons stay, and a child with another parent stays with that parent" do
      ella_played
      may = User.create!(email: "may.lee@example.sg", name: "May Lee", roles: %w[student parent])
      GuardianLink.create!(parent: may, learner: ella, invited_by: tom)
      booked = Lesson.create!(coach_profile: daniel, sport: tennis, learner: ella, payer: may, starts_at: t("2026-12-15 10:00"),
                              ends_at: t("2026-12-15 11:00"), status: "confirmed", created_via: "student_booking", rate_cents: 8000,
                              cancellation_window_hours: 24)

      close(tom)

      assert tom.reload.closed_at
      assert_equal [ "Ella", 2016 ], ella.reload.values_at(:name, :birth_year)
      assert_equal [ ella, tom ], ella_played.reload.values_at(:learner, :payer)
      assert_equal [ ella ], Children.of(may)
      assert_equal [ "confirmed", may ], booked.reload.values_at(:status, :payer), "who pays is not changed"
      assert GuardianLink.exists?(parent: tom, learner: ella), "the record of whose child she was stays"
    end

    test "a child with no other parent is kept with the records, and a link the parent sent to add another parent is closed" do
      ella_played
      invite = ParentLinks.create(tom, ella, now: Time.current)
      may = User.create!(email: "may.lee@example.sg", name: "May Lee", roles: %w[student])

      close(tom)

      assert Learner.exists?(ella.id)
      assert_equal ella, ella_played.reload.learner
      assert_equal :closed, ParentLinks.state(invite.reload, may, now: Time.current)
      assert_raises(Requests::Refused) { ParentLinks.accept(invite, may, now: Time.current) }
      assert_empty Children.of(may)
    end

    # --- A child's birth year (Joshua, P2) ------------------------------------------------------

    def parent(first) = User.create!(email: "#{first.downcase}.lee@example.sg", name: "#{first} Lee", roles: %w[student parent])
    def also_parent(first) = parent(first).tap { GuardianLink.create!(parent: _1, learner: ella, invited_by: tom) }

    test "when a child's last parent closes, the birth year goes and the name stays with the lessons" do
      ella_played
      age = -> { Coach::LessonCard.call(ella_played.reload, now: now)[:learner_age] }
      assert_equal "10 this year", age.call

      close(tom)

      assert_equal [ "Ella", nil ], ella.reload.values_at(:name, :birth_year)
      assert_equal ella, ella_played.reload.learner
      assert_nil age.call, "the coach reads no age, as for any child without a birth year"
      assert_includes Admin::DataCopy.new(tom.reload, now: now).sections.find { _1.title == "Your children" }.rows, [ "Ella", nil ]
      assert_equal 2017, learners(:chloe).reload.birth_year, "nobody else's child changes"
    end

    test "of two parents the first to close leaves the birth year, and the last one takes it along" do
      may = also_parent("May")
      close(tom)
      assert_equal 2016, ella.reload.birth_year
      close(may)
      assert_nil ella.reload.birth_year
    end

    test "a parent whose account is switched off is still a parent: the birth year stays until that account closes too" do
      may = also_parent("May")
      may.update!(switched_off_at: now)
      close(tom)
      assert_equal 2016, ella.reload.birth_year

      may.update!(closed_at: now)
      Identity::CloseAccount.sweep(now: now)
      assert_nil ella.reload.birth_year
    end

    test "a child nobody is linked to stays with whoever else pays for them; a removed parent who paid is no parent" do
      ella_played
      ella.guardian_links.delete_all
      may = parent("May")
      theirs = ella_played.dup.tap { _1.update!(payer: may, starts_at: t("2026-12-02 10:00"), ends_at: t("2026-12-02 11:00")) }
      close(tom)
      assert_equal 2016, ella.reload.birth_year, "May books for her"

      GuardianLink.create!(parent: tom, learner: ella)
      assert_equal may, theirs.reload.payer
      Identity::CloseAccount.sweep(now: now)
      assert_nil ella.reload.birth_year, "her one parent has closed, and May only paid"
    end

    test "someone with their own login keeps their birth year when a person who paid for them closes" do
      learners(:sarah_koh).update!(birth_year: 1990)
      lesson("2026-12-01 10:00", status: "completed").update!(payer: tom)
      close(tom)
      assert_equal 1990, learners(:sarah_koh).reload.birth_year
    end

    test "the hourly run does it for parents who closed before, and leaves everybody else's children alone" do
      ella
      tom.update!(closed_at: now - 20.days)
      others = Learner.where.not(id: ella.id).order(:id).pluck(:id, :birth_year)
      2.times { Identity::CloseAccount.sweep(now: now) }
      assert_nil ella.reload.birth_year
      assert_equal others, Learner.where.not(id: ella.id).order(:id).pluck(:id, :birth_year)
    end

    # --- What other people see after ------------------------------------------------------------

    test "the coach still reads the chat, is told why nobody can write in it, and can't send a message" do
      chat = Conversation.create!(coach_profile: daniel, person: sarah)
      Chat::Post.new(chat, sender: sarah, as: "student", text: "See you Tuesday").call
      close

      view = Coach::ConversationView.new(daniel, chat.reload, now: Time.current).call
      assert_equal [ "See you Tuesday" ], view[:messages].pluck(:text)
      assert_equal [ "by_them", "Sarah is no longer on HiCoach. You can still read this chat, but no new messages can be sent.", false, nil ],
                   view[:conversation].values_at(:blocked, :blocked_line, :can_block, :whatsapp_url)

      error = assert_raises(Requests::Refused) { Chat::Post.new(chat, sender: users(:daniel), as: "coach", text: "Hello?").call }
      assert_equal [ "person_switched_off", "This person has closed their account." ], [ error.code, error.message ]
      assert_equal 1, chat.messages.count
    end

    test "a chat with someone whose account is open reads as before" do
      chat = Conversation.create!(coach_profile: daniel, person: sarah)
      header = Coach::ConversationView.new(daniel, chat, now: Time.current).call[:conversation]
      assert_equal [ nil, nil, true ], header.values_at(:blocked, :blocked_line, :can_block)
      assert header[:whatsapp_url]
    end

    test "a review the student wrote stays and still counts, without their name; a switched-off author's stays hidden" do
      Review.create!(coach_profile: daniel, author: sarah, stars: 4, words: "Patient and clear")
      hidden = Review.create!(coach_profile: daniel, author: users(:marcus), stars: 1, words: "No")
      assert_equal [ "Marcus T.", "Sarah K." ], Reviews::Shown.list(daniel, now: Time.current, limit: 5).map(&:author).sort

      close
      users(:marcus).update_columns(switched_off_at: now)

      shown = Reviews::Shown.list(daniel, now: Time.current, limit: 5)
      assert_equal [ [ "A former student", 4, "Patient and clear" ] ], shown.map { [ _1.author, _1.stars, _1.words ] }
      assert_not_includes Review.shown, hidden
    end

    test "a coach can't send a closed student a lesson, and reads that the person closed their account" do
      close
      error = assert_raises(Requests::Refused) { Identity::Access.check_people!(sarah.reload) }
      assert_equal [ "person_switched_off", "This person has closed their account." ], [ error.code, error.message ]

      # Staff switched this one off: the coach reads the words they read before.
      users(:marcus).update_columns(switched_off_at: now)
      error = assert_raises(Requests::Refused) { Identity::Access.check_people!(sarah, users(:marcus)) }
      assert_equal Identity::Access::PERSON_SWITCHED_OFF, error.message
    end

    # --- What reaches a closed account later: for staff -------------------------------------------

    test "a package link sent to her is cancelled, also once other people's packages have renewed" do
      renewed = Package.create!(coach_profile: daniel, sport: tennis, hours: 10, price_cents: 95_500)
      PackagePurchase.create!(package: renewed, coach_profile: daniel, payer: users(:lisa), sport: tennis, hours: 10, price_cents: 95_500,
                              expiry_weeks: 52, status: "paid", paid_at: now, payout: "per_lesson")
      sent = PackageLink.create!(coach_profile: daniel, package: renewed, payer: sarah)
      close
      assert_equal now, sent.reload.cancelled_at
    end

    test "a lesson HiCoach decides to charge after all once she has gone is on staff's list, not lost" do
      taught = lesson("2026-12-09 07:00")
      taught.update!(status: "cancelled")
      close
      taught.update!(status: "confirmed")
      with_payments do
        assert_equal [ [ sarah, "S$80 for a lesson or class isn't charged, and won't be. HiCoach can pay the coach: open their page, under Account." ] ],
                     CloseAccount.for_staff(now: Time.current).map { [ _1.user, _1.line ] }
      end
    end

    test "a place in a class that ended and nothing charges any more is on staff's list too" do
      give_card(sarah)
      with_payments do
        group_class = make_class
        GroupClasses::Join.new(group_class, sarah, now: Time.current, myself: true).call
        travel_to group_class.ends_at + 1.minute
        sarah.update_columns(closed_at: Time.current)
        assert_includes CloseAccount.for_staff(now: Time.current).map(&:line),
                        "S$60 for a lesson or class isn't charged, and won't be. HiCoach can pay the coach: open their page, under Account."
      end
    end

    test "credit that reaches a closed student later is not passed over: the hourly run reports it and staff read it on their list" do
      close
      travel_to now + 1.hour
      assert_no_error_reported { PackageCreditsJob.perform_now }
      assert_empty CloseAccount.for_staff(now: Time.current)

      # HiCoach decides a disagreement her way after she left, and the lesson's credit comes back.
      give_credit(sarah, 60, source: "decision")
      late_link = PackageLink.create!(coach_profile: daniel, package: Package.create!(coach_profile: daniel, sport: tennis, hours: 10, price_cents: 95_500), payer: sarah)
      reports = capture_error_reports(CloseAccount::CreditLeft) { PackageCreditsJob.perform_now }

      assert_equal [ { closed_student: "User #{sarah.id}" } ], reports.map { _1.context.slice(:closed_student) }
      assert_equal [ [ sarah, "Unused: 1 h of credit with Daniel Reyes. It can't be booked with, and nothing pays it back by itself: settle it by hand." ] ],
                   CloseAccount.for_staff(now: Time.current).map { [ _1.user, _1.line ] }
      assert late_link.reload.cancelled_at, "a link made for her as she closed is cancelled"
      assert_equal 60, CreditBatch.where(payer: sarah).sole.left_minutes
    end
  end
end
