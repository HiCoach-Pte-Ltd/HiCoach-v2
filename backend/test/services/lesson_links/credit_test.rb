require "test_helper"

# A lesson link and the credit the student has with the coach (spec, "Charging and credits", 2 and
# 3): the credit pays first, and the card is held only for the rest.
module LessonLinks
  class CreditTest < ActiveSupport::TestCase
    FREE = "Free to cancel until 24 hours before.".freeze

    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)
    def lisa = users(:lisa)

    setup do
      CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
      CoachStudent.create!(coach_profile: coach, payer: lisa, learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    end

    # Wed 16 Dec is within 6 days, so a part paid by card is held on confirming.
    def make_link(**overrides)
      params = ActionController::Parameters.new({
        student: { learner_id: learners(:chloe).id, payer_id: lisa.id },
        starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false,
        place_chosen_by: "coach", location_name: "Condo court, East Coast", court_booker: "student"
      }.merge(overrides))
      Create.new(coach, params, now: now).call
    end

    def credit(minutes)
      CreditBatch.create!(payer: lisa, coach_profile: coach, sport: sports(:tennis), source: "package", minutes: minutes,
                          added_at: t("2026-12-01 10:00"), expires_on: Date.new(2030, 1, 1))
    end

    def page(link, user = lisa, at: now) = Page.new(link.reload, user, now: at)
    def confirm(link) = travel_to(now) { Confirm.new(link, lisa, now: now).call }

    def refusal_code
      yield
      nil
    rescue Requests::Refused => e
      e.code
    end

    test "credit that covers the lesson: no card is needed, nothing is held and the credit is reserved" do
      credit(120)
      link = make_link
      with_payments do |fake|
        assert_not page(link).card_needed?
        assert_equal "This lesson uses 1 h of your credit with Daniel. Nothing is charged to your card. #{FREE}", page(link).payment_line

        assert_equal :confirmed, confirm(link).status
        assert_empty fake.held
      end
      lesson = link.lesson.reload
      assert_equal [ "confirmed", 60 ], [ lesson.status, lesson.reserved_credit_minutes ]
      assert_empty lesson.card_payments
      assert_equal [ [ 60, "reserved" ] ], lesson.credit_uses.pluck(:minutes, :status)
    end

    test "credit for part of the lesson: the card is held for the rest" do
      credit(30)
      give_card(lisa)
      link = make_link
      with_payments do |fake|
        assert page(link).card_needed?
        assert_equal "This lesson uses 30 min of your credit with Daniel. S$40 is held on your card when you accept. " \
                     "It is charged when the lesson ends. This test site only takes test cards. #{FREE}", page(link).payment_line

        assert_equal :confirmed, confirm(link).status
        payment = link.lesson.card_payments.sole
        assert_equal [ "held", 4000 ], [ payment.status, payment.amount_cents ]
        assert_equal [ [ payment.intent_id, 4000 ] ], fake.held
      end
      assert_equal 30, link.lesson.reload.reserved_credit_minutes
    end

    test "someone signed out, or with no credit, sees the whole price on the card" do
      credit(120)
      link = make_link
      with_payments do
        assert_includes page(link, nil).payment_line, "S$80 is held on your card when you accept."
        assert page(link, nil).card_needed?
      end
    end

    test "before signing in, the page says it is paid by card, when, and that credit goes first, never how much there is" do
      credit(120)
      link = make_link
      with_payments do
        assert_match(/\ALessons are paid with a card issued in Singapore, after any credit you have with Daniel. S\$80 is held on your card when you accept. It is charged when the lesson ends./,
                     page(link, nil).signed_out_line)
        stranger = make_link(student: { new: true, for_child: false }, starts_at: "2026-12-17T08:00:00+08:00")
        assert_match(/\ALessons are paid with a card issued in Singapore. S\$80 is held/, page(stranger, nil).signed_out_line)
      end
    end

    # D115. The lesson is on Wed 23 Dec, so its hold is placed on Thu 17 Dec.
    test "held later: it says that a hold that fails cancels the lesson, unless a card from the old app would be asked to be changed first" do
      link = make_link(starts_at: "2026-12-23T08:00:00+08:00")
      full = "S$80 is held on your card 6 days before the lesson. It is charged when the lesson ends. If it can't be held, the lesson is cancelled."
      short = "S$80 is held on your card 6 days before the lesson. It is charged when the lesson ends."
      said = ->(user) { page(link, user).payment_line.split(" This test site").first }
      with_payments do
        card = give_card(lisa)
        assert_equal [ full, full ], [ lisa, nil ].map(&said)
        moved = V1Import.create!(v1_table: "payment_methods", v1_id: SecureRandom.uuid, v2_table: "payment_cards", v2_id: card.id, created_at: now)
        assert_equal [ short, short ], [ lisa, nil ].map(&said)
        # The 2 weeks are over by the time it is held.
        moved.update!(created_at: t("2026-12-03 07:00"))
        assert_equal [ full, full ], [ lisa, nil ].map(&said)
        # A card added here is declined as any other.
        moved.update!(created_at: now)
        card.destroy!
        give_card(lisa)
        assert_equal full, said.call(lisa)
        assert_no_match(/can't be held/, page(make_link, lisa).payment_line, "held when she accepts")
        credit(120)
        assert_no_match(/can't be held/, page(link, lisa).payment_line, "credit pays")
      end
    end

    test "with no card yet, adding one says when it is charged" do
      link = make_link
      with_payments do
        assert_match(/\ALessons are paid by card. Nothing is taken when you add your card. S\$80 is held on your card when you accept./, page(link).card_missing_line)
      end
    end

    test "a weekly lesson says the card is held for each week, not once" do
      soon = make_link(starts_at: "2026-12-17T09:00:00+08:00", repeats: true)
      later = make_link(starts_at: "2027-01-07T09:00:00+08:00", repeats: true)
      with_payments do
        assert_includes page(soon).payment_line, "S$80 for the first lesson is held on your card when you accept. " \
                                                 "Each later lesson's price is held on your card 6 days before it. A lesson is charged when it ends."
        assert_match(/\AEach lesson's price is held on your card 6 days before it. A lesson is charged when it ends./, page(later).payment_line)
      end
    end

    test "a weekly lesson needs a card whatever credit there is: the credit runs out and the lessons go on" do
      credit(120)
      link = make_link(starts_at: "2026-12-17T09:00:00+08:00", repeats: true)
      with_payments do
        assert page(link).card_needed?
        assert_equal "Your credit with Daniel is used first. Lessons your credit doesn't cover are held on your card " \
                     "6 days before they start and charged when they end. This test site only takes test cards. #{FREE}", page(link).payment_line
        assert_equal "card_needed", refusal_code { confirm(link) }
      end
    end

    test "a weekly lesson confirmed with credit reserves it for the first weeks, soonest first" do
      credit(90)
      give_card(lisa)
      link = make_link(starts_at: "2026-12-17T09:00:00+08:00", repeats: true)
      with_payments { assert_equal :confirmed, confirm(link).status }

      reserved = link.recurring_series.lessons.where(status: "confirmed").order(:starts_at).pluck(:reserved_credit_minutes)
      assert_equal [ 60, 30 ], reserved.first(2)
      assert reserved.drop(2).all?(&:zero?)
    end

    # Spec, "Charging and credits", 6 (Joshua, 12 Dec 2026): credit that arrives goes to lessons that
    # are booked. A lesson link still waiting for the student isn't booked yet.
    test "credit that arrives goes to a booked lesson first; a link still waiting reserves what is left when it is confirmed" do
      give_card(lisa)
      link = make_link
      booked = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-18 16:00"), ends_at: t("2026-12-18 17:00"))
      travel_to(now) { Credits::TopUp.call(credit(90)) }

      assert_equal [ 60, 0 ], [ booked, link.lesson ].map { _1.reload.reserved_credit_minutes }
      with_payments do
        assert_equal "This lesson uses 30 min of your credit with Daniel. S$40 is held on your card when you accept. " \
                     "It is charged when the lesson ends. This test site only takes test cards. #{FREE}", page(link).payment_line
        assert_equal :confirmed, confirm(link).status
      end
      assert_equal 30, link.lesson.reload.reserved_credit_minutes
    end

    # Spec, "Simpler booking screens": the booking page's sentences, before the student accepts.
    test "a lesson past its free cancelling says it is paid for even if cancelled, whoever pays and however" do
      late = "This lesson is less than 24 hours away: once you accept, you pay for it even if you cancel."
      link = make_link
      near = t("2026-12-15 18:00")
      with_payments do
        assert page(link, at: near).payment_line.end_with?(" #{late}"), "with a card"
        assert page(link, nil, at: near).payment_line.end_with?(" #{late}"), "signed out"
        credit(60)
        assert_equal "This lesson uses 1 h of your credit with Daniel. Nothing is charged to your card. #{late}", page(link, at: near).payment_line
      end
    end

    test "free cancelling ends to the minute, by the hours the lesson was sent with" do
      with_payments do
        on_time = make_link(starts_at: "2026-12-13T09:00:00+08:00")
        assert page(on_time).payment_line.end_with?(FREE)
        assert_includes page(on_time, at: t("2026-12-12 09:00")).payment_line, FREE
        assert_includes page(on_time, at: t("2026-12-12 09:01")).payment_line, "less than 24 hours away"

        coach.update!(cancellation_window_hours: 12)
        assert_includes page(on_time, at: t("2026-12-12 09:01")).payment_line, "less than 24 hours away"
        assert_not_includes page(on_time, at: t("2026-12-13 09:00")).payment_line, "cancel", "it has started"
      end
    end

    test "a coach whose free cancelling ends the night before" do
      coach.update!(cancellation_night_before_minute: 20 * 60)
      link = make_link
      with_payments do
        assert_includes page(link).payment_line, "Free to cancel until 8 pm the night before."
        assert_includes page(link, at: t("2026-12-15 20:30")).payment_line,
                        "This lesson is past free cancelling, 8 pm the night before: once you accept, you pay for it even if you cancel."
      end
    end

    test "where the whole lesson counts, the link says what weather does, by the rule the lesson was sent with; else nothing" do
      quarter = make_link
      coach.update!(weather_step_minutes: WeatherReport::WHOLE_LESSON)
      whole = make_link(starts_at: "2026-12-17T09:00:00+08:00")
      weekly = make_link(starts_at: "2026-12-18T09:00:00+08:00", repeats: true)
      coach.update!(weather_step_minutes: 30)
      with_payments do
        assert_not_includes page(quarter).payment_line, "weather"
        assert page(whole).payment_line.end_with?(" #{FREE} If weather stops the lesson once it has started, the whole lesson counts as played, so no credit comes back.")
        assert_includes page(weekly).payment_line, "If weather stops a lesson once it has started, the whole lesson counts as played"
      end
    end

    test "a weekly lesson whose first one is near says so, and that later ones are free to cancel" do
      link = make_link(starts_at: "2026-12-17T09:00:00+08:00", repeats: true)
      with_payments do
        assert page(link, at: t("2026-12-16 18:00")).payment_line.end_with?(
          "The first lesson is less than 24 hours away: once you accept, you pay for it even if you cancel. " \
          "Later ones are free to cancel until 24 hours before."
        )
      end
    end

    test "with payments off, the page says the credit is used" do
      credit(60)
      link = make_link
      assert_equal "This lesson uses 1 h of your credit with Daniel.", page(link).payment_line
      assert_equal "Payment comes in a later update: on this test site you accept without paying.", page(link, nil).payment_line
    end
  end
end
