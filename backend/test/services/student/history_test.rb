require "test_helper"

# Lesson history (spec, "Lesson history", Joshua, 11 Dec 2026). Sarah Koh pays for her own lesson with
# Daniel, Tue 15 Dec, 10:00 to 11:00 am, S$80.
module Student
  class HistoryTest < ActiveJob::TestCase
    def sarah = users(:sarah_koh)
    def daniel = coach_profiles(:daniel)
    def items(user = sarah, **options) = History.new(user, now: Time.current, **options).months.flat_map(&:items)
    def item(record, user = sarah) = items(user).find { _1.path == "/home/lessons/#{record.id}" }
    # The whole line, on the lesson's own page.
    def payment(record = lesson.reload, user = sarah) = PaymentLine.new(record, user).call
    # What History says at the right.
    def cost(record = lesson.reload, user = sarah) = PaymentLine.new(record, user).short

    # The line on the coach's own lesson screen.
    def coach_line = Coach::LessonDetails.new(daniel, lesson.reload, now: Time.current).call.dig(:payment, :line)

    attr_reader :lesson

    setup { travel_to t("2026-12-12 08:45") }

    def book(ends_at: t("2026-12-15 11:00"), **attributes)
      @lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: ends_at,
                                 location_name: "Kallang Tennis Centre", **attributes)
    end

    # Booked with a card held for it, taught and charged at its end.
    def teach(credit: 0, at: "2026-12-15 11:01", **attributes)
      give_card(sarah)
      give_credit(sarah, credit) if credit.positive?
      book(**attributes)
      Payments::PlaceHold.new(lesson, now: Time.current).call if Payments::PlaceHold.due?(lesson, Time.current)
      travel_to t(at)
      CardChargesJob.perform_now
      lesson.reload
    end

    test "a lesson is listed once it has ended, in the app's words, with what it cost" do
      with_payments do
        give_card(sarah)
        book
        Payments::PlaceHold.new(lesson, now: Time.current).call
        travel_to t("2026-12-15 10:59")
        assert_nil item(lesson)
        assert_not LessonPage.new(lesson, sarah, now: Time.current).past?

        travel_to t("2026-12-15 11:00")
        assert_equal "Not charged yet", payment
        assert_equal "Not charged yet", cost
        CardChargesJob.perform_now
        assert_equal "S$80", cost
        shown = item(lesson)
        assert_equal [ "Tue 15 Dec, 10:00 am", "Tennis with Daniel", "Sarah", "S$80" ],
                     [ shown.when_line, shown.title, shown.who, shown.cost ]
        page = LessonPage.new(lesson.reload, sarah, now: Time.current)
        assert page.past?
        assert_includes page.rows, [ "Payment", "S$80 charged to your card" ]
      end
    end

    test "newest first under each month, 20 to a page, with none lost or repeated" do
      25.times { |n| create_confirmed(learner: :james_wu, starts_at: t("2026-09-01 10:00") + n.days, ends_at: t("2026-09-01 11:00") + n.days, status: "completed") }
      james = users(:james_wu)
      first = History.new(james, now: Time.current)
      second = History.new(james, now: Time.current, page: "2")
      shown = [ first, second ].flat_map { |page| page.months.flat_map(&:items) }
      assert_equal 20, first.months.sum { _1.items.size }
      assert_equal shown.map(&:path).uniq, shown.map(&:path)
      assert_equal 25, shown.count { _1.when_line.include?("Sep, 10:00 am") }
      assert_equal [ nil, "/home/history?page=2" ], [ first.newer_path, first.older_path ]
      assert_equal [ "/home/history", nil ], [ second.newer_path, second.older_path ]
      assert_equal "September", second.months.last.name
      travel_to t("2027-01-05 10:00")
      assert_equal "September 2026", History.new(james, now: Time.current, page: "2").months.last.name
      assert_equal "There are no older lessons.", History.new(james, now: Time.current, page: "99999999999999999999").none_line
    end

    test "both parents see Chloe's lessons, and whose card or credit paid" do
      tom = User.create!(email: "tom@example.sg", name: "Tom Moh", password: "correct-horse", roles: [ "student" ])
      [ users(:lisa), tom ].each { GuardianLink.create!(parent: _1, learner: learners(:chloe)) }
      with_payments do
        give_card(users(:lisa))
        lessons(:chloe_today).update!(reserved_credit_minutes: 0)
        Payments::PlaceHold.new(lessons(:chloe_today), now: Time.current).call
        travel_to t("2026-12-12 12:01")
        CardChargesJob.perform_now
        assert_equal "S$80 charged to your card", payment(lessons(:chloe_today), users(:lisa))
        toms = item(lessons(:chloe_today), tom)
        assert_equal [ "Chloe's backhand with Daniel", "Chloe · Paid by Lisa", "S$80", "S$80 charged to Lisa's card" ], [ toms.title, toms.who, toms.cost, payment(lessons(:chloe_today), tom) ]
      end
    end

    test "nobody sees another family's lessons" do
      assert_nil item(lessons(:priya_done))
      assert item(lessons(:priya_done), users(:priya))
    end

    test "credit used, credit and card, and credit that came back" do
      with_payments do
        teach(credit: 30)
        assert_equal "0.5 credits used, 0 left, S$40 charged to your card", payment
        assert_equal "0.5 credits used, 0 left, S$40", cost
        Waivers::Set.new(daniel, lesson, minutes: 30, now: Time.current).call
        assert_equal "0.5 credits used, S$40 charged to your card, 0.5 credits refunded, 0.5 left", payment
        assert_equal "0.5 credits used, S$40. 0.5 credits refunded, 0.5 left", cost
      end
    end

    # Joshua, 23 Dec 2026: "It should say 1 credit used and the balance left after this transaction."
    test "a late cancellation says the credit used and what was left right then, which later bookings don't move" do
      with_payments do
        give_credit(sarah, 600)
        book
        travel_to t("2026-12-15 08:00")
        Lessons::CancelByStudent.new(sarah, lesson, scope: "this_lesson", now: Time.current).call
        create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-22 10:00"), ends_at: t("2026-12-22 11:30"))
        assert_equal [ "1 credit used, 9 left", "Cancelled. 1 credit used, 9 left" ], [ payment, cost ]
        assert_equal "1 credit used, 9 left", coach_line

        # Daniel gives all of it back: 7.5 left with the lesson booked since, and 1 more.
        Waivers::Set.new(daniel, lesson, minutes: 60, now: Time.current).call
        assert_equal [ "1 credit used, 1 credit refunded, 8.5 left", "Cancelled. 1 credit refunded, 8.5 left" ], [ payment, cost ]
        assert_equal "1 credit used, 1 credit refunded, 8.5 left", coach_line
      end
    end

    test "credit that comes back with a free cancellation says so, with what was left right then" do
      with_payments do
        give_credit(sarah, 600)
        book
        travel_to t("2026-12-13 08:00")
        Lessons::CancelByStudent.new(sarah, lesson, scope: "this_lesson", now: Time.current).call
        assert_equal [ "1 credit refunded, 10 left", "Cancelled. 1 credit refunded, 10 left" ], [ payment, cost ]
        assert_equal "1 credit refunded, 10 left", coach_line
      end
    end

    test "each length in the credit it takes, and one that isn't a quarter of an hour in hours and minutes" do
      with_payments do
        give_credit(sarah, 595)
        teach(ends_at: t("2026-12-15 11:30"), at: "2026-12-15 11:31")
        assert_equal "1.5 credits used, 8 h 25 min left", payment
        Waivers::Set.new(daniel, lesson, minutes: 35, now: Time.current).call
        assert_equal "1.5 credits used, 35 min of credit refunded, 9 left", payment
      end
    end

    test "the other parent isn't told what is left of the credit that isn't theirs" do
      tom = User.create!(email: "tom@example.sg", name: "Tom Moh", password: "correct-horse", roles: [ "student" ])
      with_payments do
        teach(credit: 120)
        assert_equal [ "1 credit used, 1 left", "1 of Sarah's credits used" ], [ payment, payment(lesson, tom) ]
      end
    end

    test "credit that all came back is one sentence, to the other parent with whose it was" do
      tom = User.create!(email: "tom@example.sg", name: "Tom Moh", password: "correct-horse", roles: [ "student" ])
      with_payments do
        teach(credit: 60)
        assert_equal "1 credit used, 0 left", cost
        Waivers::Set.new(daniel, lesson, minutes: 30, now: Time.current).call
        assert_equal "1 credit used. 0.5 credits refunded, 0.5 left", cost
        Waivers::Set.new(daniel, lesson.reload, minutes: 60, now: Time.current).call
        assert_equal "1 credit refunded, 1 left", cost
        assert_equal "1 of Sarah's credits refunded", cost(lesson.reload, tom)
      end
    end

    test "a lesson paid with credit that weather cancelled says the credit came back" do
      with_payments do
        give_credit(sarah, 60)
        book
        travel_to t("2026-12-15 09:00")
        Lessons::CancelByCoach.new(daniel, lesson, reason: "weather", scope: "this_lesson", now: Time.current).call
        assert_equal "Cancelled. 1 credit refunded, 1 left", cost
      end
    end

    # Credit is reserved as soon as Sarah has it (Credits::TopUp), so a lesson that has just ended
    # says it before the charge, with what the card still pays.
    test "a lesson that ended a moment ago says the credit reserved for it and what the card still pays" do
      with_payments do
        give_card(sarah)
        give_credit(sarah, 30)
        book
        Payments::PlaceHold.new(lesson, now: Time.current).call
        travel_to t("2026-12-15 11:00")
        assert_equal "30 min of credit reserved, S$40 not charged yet", payment
        assert_equal "30 min of credit, S$40 not charged yet", cost

        CardChargesJob.perform_now
        assert_equal "0.5 credits used, 0 left, S$40 charged to your card", payment
        assert_equal "0.5 credits used, 0 left, S$40", cost(lesson.reload)
      end
    end

    test "a lesson that ended a moment ago and that credit pays for says so, to the other parent with whose credit" do
      tom = User.create!(email: "tom@example.sg", name: "Tom Moh", password: "correct-horse", roles: [ "student" ])
      [ users(:lisa), tom ].each { GuardianLink.create!(parent: _1, learner: learners(:chloe)) }
      with_payments do
        give_credit(users(:lisa), 60)
        chloes = create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
        travel_to t("2026-12-15 11:00")
        assert_equal [ "1 h of credit reserved", "1 h of Lisa's credit reserved" ], [ users(:lisa), tom ].map { payment(chloes, _1) }
        assert_equal "1 h of credit", cost(chloes, users(:lisa))
      end
    end

    test "the bank's S$80 and HiCoach's S$40: History never says S$120 came back while the S$40 hasn't" do
      with_payments do
        teach
        paid = lesson.card_payments.sole
        refund = paid.card_refunds.create!(amount_cents: 4000)
        paid.card_disputes.create!(airwallex_id: "dst_1", stage: "CHARGEBACK", status: "LOST", amount_cents: 8000, opened_at: Time.current)
        assert_equal "S$80, S$80 back", cost
        refund.update!(status: "sent")
        assert_equal "S$80, S$80 back, S$40 going back", cost
        refund.update!(status: "done")
        assert_equal "S$80, S$120 back", cost
        refund.update!(status: "failed")
        assert_equal "S$80, S$80 back", cost
      end
    end

    test "money HiCoach gave back says whether it has gone" do
      with_payments do
        teach
        refund = lesson.card_payments.sole.card_refunds.create!(amount_cents: 4000)
        assert_equal "S$80 charged to your card, S$40 is going back", payment
        assert_equal "S$80, S$40 going back", cost
        refund.update!(status: "done")
        assert_equal "S$80 charged to your card, S$40 went back", payment
        assert_equal "S$80, S$40 back", cost
        refund.update!(status: "failed", failure_reason: "Card closed")
        assert_equal "S$80 charged to your card, S$40 couldn't be sent back", payment
        assert_equal "S$80", cost
      end
    end

    test "a card that was declined: owed, then paid another way or let go" do
      with_payments do |fake|
        give_card(sarah)
        book
        fake.decline_with = "issuer_declined"
        travel_to t("2026-12-15 11:01")
        CardChargesJob.perform_now
        assert_equal "S$80 not paid yet", payment
        assert_equal "S$80 to pay", cost
        { "hicoach" => "S$80 paid to HiCoach", "coach" => "S$80 paid to Daniel", "nobody" => "Nothing to pay" }.each do |to, line|
          lesson.reload.unpaid_charge.update!(paid_at: Time.current, paid_to: to)
          assert_equal line, payment
        end
        assert_equal "Nothing to pay", cost
      end
    end

    test "a late cancellation is listed at once with its charge, a free one once its time has passed" do
      with_payments do
        give_card(sarah)
        book
        Payments::PlaceHold.new(lesson, now: Time.current).call
        free = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-17 10:00"), ends_at: t("2026-12-17 11:00"))
        travel_to t("2026-12-15 08:00")
        [ lesson, free ].each { Lessons::CancelByStudent.new(sarah, _1, scope: "this_lesson", note: nil, now: Time.current).call }
        CardChargesJob.perform_now
        assert_equal [ "Cancelled, S$80", "S$80 charged to your card" ], [ item(lesson).cost, payment ]
        assert_nil item(free)
        travel_to t("2026-12-17 11:00")
        assert_equal [ "Cancelled", "Nothing charged" ], [ item(free).cost, payment(free.reload) ]
      end
    end

    test "a lesson no one cancelled says why, under the lesson" do
      book
      lesson.update!(status: "cancelled")
      cancellation = Cancellation.create!(lesson: lesson, reason: "coach_no_show", inside_window: true)
      travel_to t("2026-12-15 11:01")
      assert_equal [ "Daniel didn't show up", true ], [ item(lesson).cost, item(lesson).cost_under? ]
      cancellation.update!(reason: "failed_hold")
      assert_equal [ "Cancelled. Your payment couldn't be held", true ], [ item(lesson).cost, item(lesson).cost_under? ]
      assert_equal "Cancelled. Sarah's payment couldn't be held", cost(lesson.reload, users(:lisa))
      cancellation.update!(detail: "not_approved")
      assert_equal [ "Cancelled. You didn't approve the payment", "Cancelled. Sarah didn't approve the payment" ], [ cost(lesson.reload, sarah), cost(lesson, users(:lisa)) ]
      cancellation.update!(detail: "approval_shut")
      assert_equal "Cancelled. The payment couldn't be approved while HiCoach was closed", cost(lesson.reload, sarah)
      cancellation.update!(detail: "out_of_reach")
      assert_equal "Cancelled. HiCoach couldn't reach the bank", cost(lesson.reload, sarah)
    end

    test "a request taken back, declined, or inside a holiday was never a lesson" do
      times = { starts_at: t("2026-12-15 13:00"), ends_at: t("2026-12-15 14:00") }
      taken_back = create_request(learner: :sarah_koh, **times)
      declined = create_request(learner: :sarah_koh, **times)
      withdrawn = create_request(learner: :sarah_koh, **times)
      accepted = create_request(learner: :sarah_koh, **times)
      accepted.update!(status: "confirmed")
      declined.update!(status: "declined")
      { taken_back => "request_withdrawn", withdrawn => "coach", accepted => "coach" }.each do |request, reason|
        request.update!(status: "cancelled")
        Cancellation.create!(lesson: request, reason: reason, inside_window: false)
      end
      travel_to t("2026-12-15 14:00")
      assert_equal [ nil, nil, nil ], [ taken_back, declined, withdrawn ].map { item(_1) }
      assert_equal "Cancelled", item(accepted).cost
    end

    # With EXISTS, PostgreSQL reads everybody's lesson events into a hash for each page once there are many. Here there
    # are few, so the ways it prefers for few are switched off.
    test "a cancelled lesson's own events are asked for, never everybody's" do
      database = ActiveRecord::Base.connection
      %w[indexscan indexonlyscan bitmapscan].each { database.execute("SET LOCAL enable_#{_1} = off") }
      plan = database.select_values("EXPLAIN #{History.past_lessons(Family.lessons(sarah), Time.current).to_sql}").join("\n")
      assert_match "lesson_events", plan
      assert_no_match "hashed", plan
    end

    test "where payments are off, only what was recorded is said" do
      book
      travel_to t("2026-12-15 11:01")
      assert_nil payment
      assert_nil cost
      lesson.update!(status: "completed", reserved_credit_minutes: 60)
      assert_equal "1 credit used", payment
    end

    test "a free lesson is free" do
      book(rate_cents: 0)
      lesson.update!(status: "completed")
      travel_to t("2026-12-15 11:01")
      assert_equal "Free", payment
      assert_equal "Free", cost
    end

    test "a lesson a promo code pays for in full is free, before and after it is finished" do
      with_payments do
        book(promo_code: PromoCode.create!(code: "FREEHIT", coach_profile: daniel, percent_off: 100))
        travel_to t("2026-12-15 11:01")
        assert_equal [ "Free", "Free" ], [ payment, cost ]
        lesson.update!(status: "completed")
        assert_equal [ "Free", "Free" ], [ payment, cost ]
      end
    end

    def make_class(**more)
      CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
      params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 4,
                 min_students: 2, title: "Beginners' clinic",
                 rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 }, { students: 4, hourly_rate_cents: 5500 } ] }.merge(more)
      GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: Time.current).call
    end

    test "a group class is listed with the price charged and opens its page; a place given up opens nothing" do
      with_payments do
        group_class = make_class
        %i[sarah_koh marcus priya].each do |who|
          give_card(users(who))
          GroupClasses::Join.new(group_class, users(who), now: Time.current, myself: true).call
        end
        GroupClasses::Leave.new(group_class, users(:priya), learner_id: learners(:priya).id, scope: "this_class", now: Time.current).call
        assert_empty items.select { _1.title.include?("clinic") }
        travel_to t("2026-12-16 09:00")
        assert_equal "Not charged yet", items.first.cost
        ClassPaymentsJob.perform_now
        shown = items.first
        assert_equal [ "Beginners' clinic with Daniel", "Wed 16 Dec, 8:00 am", "S$60", nil, group_class.id, "/g/#{group_class.shared_code}" ],
                     [ shown.title, shown.when_line, shown.cost, shown.id, shown.class_id, shown.path ]
        gone = items(users(:priya)).first
        assert_equal [ "Cancelled", nil, nil ], [ gone.cost, gone.class_id, gone.path ]
      end
    end

    test "a weekly class opens the week that was tapped, and a cancelled week opens nothing" do
      first = make_class(repeats: true)
      %i[sarah_koh marcus].each { GroupClasses::Join.new(first, users(_1), now: Time.current, myself: true).call }
      second = first.group_class_series.group_classes.find_by!(starts_at: t("2026-12-23 08:00"))
      second.update_columns(status: "cancelled", cancelled_reason: "coach")
      travel_to t("2026-12-24 09:00")
      assert_equal [ [ "Wed 23 Dec, 8:00 am", nil, nil ],
                     [ "Wed 16 Dec, 8:00 am", first.id, "/g/#{first.shared_code}?week=2026-12-16" ] ],
                   items.select { _1.title.include?("clinic") }.map { [ _1.when_line, _1.class_id, _1.path ] }
    end

    test "someone new has nothing yet" do
      user = User.create!(email: "new.person@example.sg", name: "New Person", password: "correct-horse", roles: [ "student" ])
      history = History.new(user, now: Time.current)
      assert_empty history.months
      assert_equal "Nothing here yet. A lesson is listed here once it has ended.", history.none_line
    end
  end
end
