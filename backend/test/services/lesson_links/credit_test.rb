require "test_helper"

# A lesson link and the credit the student has with the coach (spec, "Charging and credits", 2 and
# 3): the credit pays first, and the card is held only for the rest.
module LessonLinks
  class CreditTest < ActiveSupport::TestCase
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

    def page(link, user = lisa) = Page.new(link.reload, user, now: now)
    def confirm(link) = Confirm.new(link, lisa, now: now).call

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
        assert_equal "This lesson uses 1 h of your credit with Daniel. Nothing is charged to your card.", page(link).payment_line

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
                     "It is charged when the lesson ends. This test site only takes test cards.", page(link).payment_line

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
        assert_equal "Lessons are paid by card, after any credit you have with Daniel. S$80 is held on your card when you accept. " \
                     "It is charged when the lesson ends. This test site only takes test cards.", page(link, nil).signed_out_line
        stranger = make_link(student: { new: true, for_child: false }, starts_at: "2026-12-17T08:00:00+08:00")
        assert_match(/\ALessons are paid by card. S\$80 is held/, page(stranger, nil).signed_out_line)
      end
    end

    test "with no card yet, adding one says when it is charged" do
      link = make_link
      with_payments do
        assert_match(/\ALessons are paid by card. Nothing is taken when you add it. S\$80 is held on your card when you accept./, page(link).card_missing_line)
      end
    end

    test "until when cancelling is free is said before accepting" do
      assert_equal "Free to cancel until Tue 15 Dec, 8:00 am. After that you pay for the lesson in full.", page(make_link).cancel_line
      late = make_link(starts_at: "2026-12-12T18:00:00+08:00")
      assert_equal "This lesson is less than 24 hours away: once you accept, you pay for it even if you cancel.", page(late).cancel_line

      weekly = make_link(starts_at: "2026-12-17T09:00:00+08:00", repeats: true)
      assert_equal "Each lesson is free to cancel until 24 hours before. After that you pay for it in full.", page(weekly).cancel_line
      weekly.first_lesson.update!(cancellation_night_before_minute: 1200)
      assert_equal "Each lesson is free to cancel until 8 pm the night before. After that you pay for it in full.", page(weekly).cancel_line
      late_weekly = make_link(starts_at: "2026-12-12T19:00:00+08:00", repeats: true)
      assert_equal "The first lesson is less than 24 hours away: once you accept, you pay for it even if you cancel. " \
                   "Each later lesson is free to cancel until 24 hours before. After that you pay for it in full.", page(late_weekly).cancel_line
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
                     "6 days before they start and charged when they end. This test site only takes test cards.", page(link).payment_line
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
                     "It is charged when the lesson ends. This test site only takes test cards.", page(link).payment_line
        assert_equal :confirmed, confirm(link).status
      end
      assert_equal 30, link.lesson.reload.reserved_credit_minutes
    end

    test "with payments off, the page says the credit is used" do
      credit(60)
      link = make_link
      assert_equal "This lesson uses 1 h of your credit with Daniel.", page(link).payment_line
      assert_equal "Payment comes in a later update: on this test site you accept without paying.", page(link, nil).payment_line
    end
  end
end
