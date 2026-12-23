require "test_helper"

module Waivers
  class SetTest < ActiveSupport::TestCase
    # Sat 12 Dec 2026 8:45 am: Marcus 9:00 am today; Priya Sun 13 Dec 8:00 am; James Wong's late
    # cancellation is fixture data.
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)

    # Credits::TopUp reads the clock itself, so the sample time is also the clock's.
    setup { travel_to(now) }

    def waive(fixture, minutes, now: self.now)
      Set.new(coach, lessons(fixture), minutes: minutes, now: now).call
    end

    def waive_error(fixture, minutes, now: self.now)
      assert_raises(::Requests::Refused) { waive(fixture, minutes, now: now) }.code
    end

    def cancel(fixture, reason)
      Lessons::CancelByCoach.new(coach, lessons(fixture), reason: reason, scope: "this_lesson", now: now).call
    end

    test "waiving 35 min of James Wong's late cancellation" do
      waived = waive(:james_wong_cancelled, 35)
      assert_equal cancellations(:james_wong_late), waived
      assert_equal 35, cancellations(:james_wong_late).reload.credit_back_minutes
      assert_equal [ now, users(:daniel) ], waived.values_at(:waived_at, :waived_by)
    end

    test "waiving all of it leaves Daniel's earnings alone" do
      before = Coach::HomeSummary.new(coach, now: now).call.dig(:month, :earned_cents)
      waive(:james_wong_cancelled, 60)
      assert_equal before, Coach::HomeSummary.new(coach, now: now).call.dig(:month, :earned_cents)
    end

    test "staff's history of the lesson says what was waived, by whom, and that it isn't when nothing was" do
      lessons(:james_wong_cancelled).update!(created_at: t("2026-12-01 09:00"))
      history = -> { Admin::LessonTimeline.new(lessons(:james_wong_cancelled).reload).rows.map { [ _1.what, _1.who, _1.at ] } }
      assert_empty history.call.select { |what,| what.include?("waived") }
      waive(:james_wong_cancelled, 35)
      assert_equal [ "Coach waived the late cancellation: 35 min of the 1 h given back as credit", "Daniel Reyes", now ], history.call.last
      waive(:james_wong_cancelled, 60)
      assert_equal "Coach waived the late cancellation: all 1 h given back as credit", history.call.last.first
    end

    test "an amount that is not a step is refused" do
      [ 0, 6, 65, nil, -5 ].each { |m| assert_equal "invalid_amount", waive_error(:james_wong_cancelled, m) }
      assert_nil cancellations(:james_wong_late).reload.waived_minutes
    end

    test "the student asked inside the window can be waived; weather cannot" do
      cancel(:priya_next_sunday, "student_asked")
      assert_equal 60, waive(:priya_next_sunday, 60).credit_back_minutes
      cancel(:marcus_today, "weather")
      assert_equal "not_waivable", waive_error(:marcus_today, 5)
    end

    test "a lesson with nothing to waive is not waivable" do
      assert_equal "not_waivable", waive_error(:marcus_today, 5)
    end

    test "the coach can waive again or change the amount, up or down" do
      [ 35, 50, 10 ].each { waive(:james_wong_cancelled, _1); travel 1.second }
      assert_equal 10, cancellations(:james_wong_late).reload.waived_minutes
      assert_equal [ 50, 10 ], Notification.where(kind: "cancellation_waived").order(:created_at).last.data.values_at("previous_minutes", "minutes")
      assert_equal [ nil, 35, 50 ], Notification.where(kind: "cancellation_waived").order(:created_at).map { _1.data["previous_minutes"] }
    end

    test "the payer is told" do
      waive(:james_wong_cancelled, 35)
      n = Notification.find_by!(kind: "cancellation_waived")
      assert_equal [ lessons(:james_wong_cancelled).payer, lessons(:james_wong_cancelled), { "minutes" => 35, "previous_minutes" => nil } ],
                   [ n.user, n.lesson, n.data ]
    end

    test "test_total_back_never_exceeds_lesson" do
      Weather::Report.new(coach, lessons(:marcus_today), stopped_at: t("2026-12-12 09:20"), now: t("2026-12-12 09:25")).call
      later = t("2026-12-12 09:30")
      assert_equal "invalid_amount", waive_error(:marcus_today, 35, now: later) # only 30 min were played
      waive(:marcus_today, 30, now: later)
      assert_equal 60, lessons(:marcus_today).weather_report.reload.credit_back_minutes
      assert Notification.exists?(user: users(:marcus), kind: "weather_waived")
    end

    test "no change after 2 weeks past the lesson's end" do
      ends = lessons(:james_wong_cancelled).ends_at
      assert_equal "not_waivable", waive_error(:james_wong_cancelled, 35, now: ends + 14.days + 60)
      assert waive(:james_wong_cancelled, 35, now: ends + 14.days)
    end

    test "test_second_call_changes_nothing" do
      2.times { waive(:james_wong_cancelled, 35) }
      assert_equal 1, Notification.where(kind: "cancellation_waived").count
    end

    test "a waiver taken back to the same amount later records nothing, a new amount stamps the date" do
      waive(:james_wong_cancelled, 35)
      waive(:james_wong_cancelled, 35, now: now + 1.day)
      assert_equal now, cancellations(:james_wong_late).reload.waived_at
      waive(:james_wong_cancelled, 40, now: now + 1.day)
      assert_equal now + 1.day, cancellations(:james_wong_late).reload.waived_at
    end

    # ---- A lesson that was taught (CreditRefund): Alex's on Sun 6 Dec, Priya's on Tue 1 Dec ----

    test "giving back 30 min of a lesson that was taught adds credit and tells the payer" do
      given = waive(:alex_sun, 30)
      assert_kind_of CreditRefund, given
      assert_equal [ 30, now, users(:daniel) ], given.values_at(:waived_minutes, :waived_at, :waived_by)
      batch = CreditBatch.find_by!(lesson: lessons(:alex_sun), source: "refund")
      assert_equal [ users(:alex), 30, Credits.given_back_expires_on(now) ], batch.values_at(:payer, :minutes, :expires_on)
      note = Notification.find_by!(kind: "lesson_credit_given")
      assert_equal [ users(:alex), lessons(:alex_sun), 30, nil ], [ note.user, note.lesson, note.data["minutes"], note.data["previous_minutes"] ]
    end

    test "the amount given back for a taught lesson can be changed, and stays one batch of credit" do
      # Alex has nothing else booked that would take the credit.
      lessons(:alex_next_sunday).update_columns(status: "completed")
      [ 30, 60, 10 ].each { waive(:alex_sun, _1); travel 1.second }
      assert_equal [ 10 ], CreditBatch.where(lesson: lessons(:alex_sun), source: "refund").pluck(:minutes)
      assert_equal 1, CreditRefund.where(lesson: lessons(:alex_sun)).count
      assert_equal [ nil, 30, 60 ], Notification.where(kind: "lesson_credit_given").order(:created_at).map { _1.data["previous_minutes"] }
      [ 0, 7, 65 ].each { |m| assert_equal "invalid_amount", waive_error(:alex_sun, m) }
    end

    # Alex's lesson of Sun 13 Dec is booked on the card: it takes the credit at once (Credits::TopUp),
    # and credit a lesson has booked with is never taken back.
    test "credit given back goes to the lesson Alex has booked, and then it can't be brought below that" do
      waive(:alex_sun, 60)
      assert_equal 60, lessons(:alex_next_sunday).reload.reserved_credit_minutes

      refused = assert_raises(::Requests::Refused) { waive(:alex_sun, 10) }
      assert_equal [ "invalid_amount", "Alex's lessons already use 1 h of it, so you can't give back less." ], [ refused.code, refused.message ]
      assert_equal 60, CreditRefund.find_by!(lesson: lessons(:alex_sun)).waived_minutes, "what the lesson says is what Alex has"
      assert_equal [ 60 ], CreditBatch.where(lesson: lessons(:alex_sun), source: "refund").pluck(:minutes)
      assert_equal 60, lessons(:alex_next_sunday).reload.reserved_credit_minutes
      assert_equal 1, Notification.where(kind: "lesson_credit_given").count, "Alex isn't told of a change that wasn't made"
    end

    test "the amounts offered stop at what Alex's lessons use, and the lowest says why" do
      options = -> { ::Coach::LessonDetails.new(coach, lessons(:alex_sun).reload, now: now).call.dig(:refund, :waiver, :options) }
      assert_equal 5, options.call.first[:minutes]
      assert_not_includes options.call.first[:lines].join, "already use"

      waive(:alex_sun, 30)
      assert_equal (30..60).step(5).to_a, options.call.map { _1[:minutes] }
      assert_equal "Alex's lessons already use 30 min of it, so you can't give back less.", options.call.first[:lines].last
      assert_not_includes options.call.second[:lines].join, "already use"

      waive(:alex_sun, 60)
      assert_equal [ 60 ], options.call.map { _1[:minutes] }

      # Once the lesson that used it is gone, all of the amounts are back.
      lessons(:alex_next_sunday).update!(status: "declined")
      assert_equal 5, options.call.first[:minutes]
    end

    test "a taught lesson can be given back from its end until 2 weeks after it" do
      assert_equal "not_waivable", waive_error(:marcus_today, 30, now: t("2026-12-12 09:59"))
      # Past its end and not charged yet (or on a site with payments off): still "confirmed".
      assert_equal 30, waive(:marcus_today, 30, now: t("2026-12-12 10:00")).waived_minutes
      assert_equal 60, waive(:alex_sun, 60, now: t("2026-12-20 09:00")).waived_minutes
      assert_equal "not_waivable", waive_error(:priya_done, 30, now: t("2026-12-15 19:01"))
    end

    test "a free lesson and one that was never paid for can't be given back" do
      lessons(:alex_sun).update!(rate_cents: 0)
      assert_equal "not_waivable", waive_error(:alex_sun, 30)
      UnpaidCharge.create!(lesson: lessons(:priya_done), payer: users(:priya), amount_cents: 8_000, reason: "card_declined")
      assert_equal "not_waivable", waive_error(:priya_done, 30)
      UnpaidCharge.update_all(paid_at: now)
      assert_equal 30, waive(:priya_done, 30).waived_minutes
    end

    test "a lesson moved from the old app can be given back only if it was paid for there" do
      lessons(:priya_done).update!(paid_in_old_app: false)
      assert_equal "not_waivable", waive_error(:priya_done, 30)
      assert_nil ::Coach::LessonDetails.new(coach, lessons(:priya_done), now: now).call[:refund]
      lessons(:priya_done).update!(paid_in_old_app: true)
      assert_equal 30, waive(:priya_done, 30).waived_minutes
    end
  end
end
