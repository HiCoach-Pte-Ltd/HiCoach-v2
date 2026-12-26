require "test_helper"

module Student
  # S618. Sat 12 Dec, 8:45 am. Chloe's lesson of Wed 16 Dec, 10 am, which Lisa pays for, may be moved sooner. Each story that
  # says the lesson is cancelled moves it and lets CardHoldsJob look.
  class CardFirstTest < ActiveSupport::TestCase
    NOW = "2026-12-12 08:45"
    TONIGHT = "2026-12-12 20:00"
    BY_NOW = "This lesson is cancelled if there is no card by Tue 15 Dec, 10:00 am. Add your card in Account, Your card."
    IF_IT_STAYS = BY_NOW.sub("This lesson", "If the lesson stays on Wed 16 Dec, 10:00 am, it")
    NO_CARD = "too soon to add a card afterwards: once you accept, the lesson is cancelled. You have no card that works: add one first, in Account, Your card."

    setup { lisa.update!(airwallex_customer_id: "cus_lisa") }

    def lisa = users(:lisa)
    def lesson = @lesson ||= create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"))
    def page(user = lisa) = LessonPage.new(lesson.reload, user, now: t(NOW))

    def asked(*times, by: users(:daniel), **attributes)
      RescheduleRequest.create!(lesson: lesson, requested_by: by, scope: "this_lesson", new_starts_at: t(times.first),
                                new_ends_at: t(times.first) + 1.hour, created_at: t("2026-12-12 08:00"), **attributes).tap do |request|
        times.each { request.reschedule_request_times.create!(starts_at: t(_1), ends_at: t(_1) + 1.hour) } if times.many?
      end
    end

    def hold_cards(at = "2026-12-12 08:50") = travel_to(t(at)) { CardHoldsJob.perform_now }

    def accept(request, by: lisa)
      travel_to(t(NOW)) { Reschedules::Answer.new(request, by: by, accept: true, now: t(NOW)).call }
      hold_cards
    end

    test "with no card, the coach's request says what accepting does, and the page's own line is of the time the lesson has" do
      with_payments do
        assert_equal BY_NOW, page.add_card_line
        request = asked(TONIGHT)
        assert_equal "The new time is #{NO_CARD}", page.request_card.lines.last
        assert_equal IF_IT_STAYS, page.add_card_line

        accept(request)
        assert_equal [ t(TONIGHT), "cancelled", "failed_hold" ], [ lesson.reload.starts_at, lesson.status, lesson.cancellation.reason ]
      end
    end

    # Read at 6:55 pm, 5 minutes before the last moment for a card, and pressed 5 minutes after it.
    test "accepting on a card read before the new time was too soon moves nothing and says what to do first" do
      with_payments do
        lesson.update!(cancellation_window_hours: 12)
        request = asked("2026-12-13 19:00")
        shown = ->(at) { RequestCard.new(request.reload, lisa, now: t(at)).choices.sole.shown }
        press = ->(sent) { Reschedules::Answer.new(request.reload, by: lisa, accept: true, now: t("2026-12-12 19:05"), shown: sent).call }

        refused = assert_raises(::Requests::Refused) { press.(shown.("2026-12-12 18:55")) }
        assert_equal [ "shown_changed", "The new time is now too soon to put your card right afterwards, so nothing is moved yet. Put your card right first." ],
                     [ refused.code, refused.message ]
        assert_equal [ "waiting", t("2026-12-16 10:00") ], [ request.reload.status, lesson.reload.starts_at ]

        press.(shown.("2026-12-12 19:05"))
        assert_equal t("2026-12-13 19:00"), lesson.reload.starts_at
      end
    end

    test "with several times, it says up to which it is too soon" do
      with_payments do
        request = asked(TONIGHT, "2026-12-13 08:00", "2026-12-14 18:00")
        assert_equal "A time up to Sun 13 Dec, 8:00 am is #{NO_CARD}", page.request_card.lines.last
        request.reschedule_request_times.last.destroy!
        assert_equal "These times are #{NO_CARD}", page.request_card.lines.last
      end
    end

    test "a payment that waits for the bank is approved first" do
      give_card(lisa)
      lesson
      with_payments do |bank|
        bank.needs_action = true
        hold_cards("2026-12-12 08:00")
        request = asked(TONIGHT)
        assert_equal "The new time is too soon to approve the payment afterwards: once you accept, the lesson is cancelled. " \
                     "Your bank still wants you to approve it: do that first.", page.request_card.lines.last
        assert_equal "Your bank wants you to approve the payment for this lesson. If the lesson stays on Wed 16 Dec, 10:00 am, " \
                     "approve it by Tue 15 Dec, 10:00 am, or the lesson is cancelled.", page.approve_line
        accept(request)
        assert_equal "cancelled", lesson.reload.status
      end
    end

    test "a declined card from the old app is replaced first" do
      card = give_card(lisa)
      lesson
      V1Import.create!(v1_table: "payment_methods", v1_id: SecureRandom.uuid, v2_table: "payment_cards", v2_id: card.id, created_at: t("2026-12-10 08:00"))
      with_payments do |bank|
        bank.decline_with = "insufficient_funds"
        hold_cards("2026-12-12 08:00")
        request = asked(TONIGHT)
        assert_equal "The new time is too soon to add another card afterwards: once you accept, the lesson is cancelled. " \
                     "Your card was declined: add another first, in Account, Your card.", page.request_card.lines.last
        assert_equal "Your card was declined. If the lesson stays on Wed 16 Dec, 10:00 am, it is cancelled if there is no working card " \
                     "by Tue 15 Dec, 10:00 am. Add another card in Account, Your card.", page.add_card_line
        accept(request)
        assert_equal "cancelled", lesson.reload.status
      end
    end

    test "a time that has passed is left out, and the others are still warned about" do
      with_payments do
        request = asked(TONIGHT, "2026-12-13 12:00")
        read = t("2026-12-12 20:30")
        assert_equal "The new time is #{NO_CARD}", RequestCard.for(lesson, lisa, now: read).lines.last
        travel_to(read) { Reschedules::Answer.new(request, by: lisa, accept: true, now: read, starts_at: t("2026-12-13 12:00")).call }
        hold_cards("2026-12-12 20:35")
        assert_equal "cancelled", lesson.reload.status
      end
    end

    # It came over as booked for the 48 hours after the move from the old app: there it goes ahead without a card.
    test "a lesson from the old app, moved past its 48 hours, is warned about, and its own line is of the time it has" do
      @lesson = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-12 18:00"), ends_at: t("2026-12-12 19:00"))
      V1Import.create!(v1_table: "bookings", v1_id: SecureRandom.uuid, v2_table: "lessons", v2_id: lesson.id,
                       created_at: t("2026-12-10 20:00"), booked_for: lesson.starts_at)
      with_payments do
        goes_ahead = "This lesson isn't paid for yet. It goes ahead. Add your card in Account, Your card, and S$80 is taken when it ends."
        request = asked("2026-12-12 19:00")
        assert_nil page.request_card.card_first_line, "still inside them"
        assert_equal goes_ahead, page.add_card_line
        request.destroy!

        request = asked("2026-12-12 19:00", "2026-12-13 07:00")
        assert_equal "These times are #{NO_CARD}", page.request_card.lines.last
        assert_equal goes_ahead.sub("It goes", "If the lesson stays on Sat 12 Dec, 6:00 pm, it goes"), page.add_card_line
        travel_to(t(NOW)) { Reschedules::Answer.new(request, by: lisa, accept: true, now: t(NOW), starts_at: t("2026-12-13 07:00")).call }
        hold_cards
        assert_equal "cancelled", lesson.reload.status
      end
    end

    test "who asks for such a time reads it before asking and while the coach hasn't answered" do
      line = "too soon to add a card afterwards: once Daniel accepts, the lesson is cancelled. You have no card that works: add one first, in Account, Your card."
      with_payments do
        move = MovePage.new(lesson, lisa, now: t(NOW))
        shown = move.days.flat_map(&:slots).map { Time.zone.iso8601(_1.value) }
        last = shown.select { _1 <= t(NOW) + 24.hours }.max
        assert_equal "A time up to #{Copy.day_time(last)} is #{line}", move.intro_lines.last

        request = asked(TONIGHT, by: lisa)
        assert_equal "The new time is #{line}", page.own_request_card.lines.last
        assert_equal IF_IT_STAYS, page.add_card_line
        accept(request, by: users(:daniel))
        assert_equal "cancelled", lesson.reload.status
      end
    end

    test "nothing is said when the lesson stays, or to the other parent" do
      says = ->(user = lisa) { page(user).request_card.card_first_line }
      request = asked(TONIGHT)
      assert_nil says.call, "payments are off"
      with_payments do
        assert says.call
        GuardianLink.create!(parent: users(:marcus), learner: learners(:chloe))
        assert_nil says.(users(:marcus))

        request.update!(new_starts_at: t("2026-12-14 18:00"), new_ends_at: t("2026-12-14 19:00"))
        assert_nil says.call, "there is time to add a card"
        assert_equal BY_NOW, page.add_card_line

        request.update!(new_starts_at: t(TONIGHT), new_ends_at: t(TONIGHT) + 1.hour)
        lesson.update!(reserved_credit_minutes: 60)
        assert_nil says.call, "credit pays for it"
        lesson.update!(reserved_credit_minutes: 0)

        give_card(lisa)
        assert_nil says.call, "there is a card to try"
        accept(request)
        assert_equal "confirmed", lesson.reload.status
      end
    end
  end
end
