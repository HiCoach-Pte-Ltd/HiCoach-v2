require "test_helper"

module Lessons
  class CancelByStudentTest < ActiveSupport::TestCase
    # Sat 12 Dec 2026 8:45 am: Chloe's Saturday series (paid by Lisa, with credits) has lessons today
    # 11:00 am, Sat 19 Dec and Sat 2 Jan; Priya's Sun 13 Dec 8:00 am is less than 24 hours away and
    # Alex's Sun 13 Dec 10:00 am is more.
    def now = t("2026-12-12 08:45")
    def chloe = recurring_series(:chloe_saturdays)

    def cancel(fixture, by:, scope: "this_lesson", note: nil, now: self.now)
      CancelByStudent.new(users(by), lessons(fixture), scope: scope, note: note, now: now).call
    end

    def refusal(fixture, **options) = assert_raises(::Requests::Refused) { cancel(fixture, **options) }.code

    test "cancelling before the window closes is free" do
      cancel(:alex_next_sunday, by: :alex)
      l = lessons(:alex_next_sunday).reload
      assert_equal [ "cancelled", "student", false, false ], [ l.status, l.cancellation.reason, l.cancellation.inside_window, l.cancellation.charged? ]
      assert_equal [ users(:alex), now ], [ l.cancellation.cancelled_by, l.cancellation.cancelled_at ]
      assert_equal 0, PenaltyPoint.count
    end

    test "cancelling inside the window is charged, and gives the coach no penalty point" do
      cancel(:priya_next_sunday, by: :priya)
      c = lessons(:priya_next_sunday).reload.cancellation
      assert_equal [ "student", true, true, true ], [ c.reason, c.inside_window, c.charged?, c.late? ]
      assert_equal 0, PenaltyPoint.count
    end

    test "the coach is told, with the student's note" do
      cancel(:alex_next_sunday, by: :alex, note: "  Flying to   Penang.\n")
      n = Notification.find_by!(kind: "lesson_cancelled_by_student")
      assert_equal [ users(:daniel), lessons(:alex_next_sunday) ], [ n.user, n.lesson ]
      assert_equal({ "starts_at" => "2026-12-13T10:00:00+08:00", "ends_at" => "2026-12-13T11:00:00+08:00", "scope" => "this_lesson",
                     "note" => "Flying to Penang.",
                     "lessons" => [ { "starts_at" => "2026-12-13T10:00:00+08:00", "ends_at" => "2026-12-13T11:00:00+08:00", "charged" => false } ] }, n.data)
      assert_equal "Flying to Penang.", lessons(:alex_next_sunday).reload.cancellation.note
      assert_not Notification.exists?(kind: "series_cancelled_by_student")
    end

    # What the coach reads: a card pays minutes later and can still say no, package credit has paid by then, and credit
    # the coach already had the money for adds nothing.
    test "a late cancellation says how the coach is paid for it" do
      travel_to now
      give_card(users(:priya))
      said = ->(lesson) { Push::Words.for(Notification.find_by!(kind: "lesson_cancelled_by_student", lesson: lesson)).body[/Counts as.*/] }
      with_payments do
        cancel(:priya_next_sunday, by: :priya)
        assert_equal "Counts as Priya's late cancellation. You're paid for it once Priya's payment goes through.", said.(lessons(:priya_next_sunday))

        sunday = ->(hour, minutes) { create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-13 07:00") + hour.hours, ends_at: t("2026-12-13 07:00") + hour.hours + minutes.minutes) }
        late = ->(lesson) { CancelByStudent.new(users(:sarah_koh), lesson, scope: "this_lesson", now: now).call && said.(lesson) }
        buy = lambda do |payout|
          deal = { coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hours: 2, price_cents: 16_000, payout: payout, expiry_weeks: 52 }
          Packages::Buy.grant(PackagePurchase.create!(package: Package.create!(deal), payer: users(:sarah_koh), **deal), charged_cents: 16_000, now: now)
        end

        each = buy.("per_lesson").hour_cents
        assert_equal "Counts as Sarah's late cancellation. You earned #{Copy.money(each)} for it.", late.(sunday.(0, 60))
        # The package's last hour, and the card for the other half hour.
        both = late.(sunday.(-1, 90))
        assert_match(/\ACounts as Sarah's late cancellation\. You earned S\$[\d.]+ for it, and the rest comes once Sarah's payment goes through\.\z/, both)

        buy.("upfront")
        assert_equal "Counts as Sarah's late cancellation.", late.(sunday.(0, 60))
      end
    end

    test "a note is optional, and can't be longer than 300 characters" do
      assert_no_difference([ "Cancellation.count", "Notification.count" ]) do
        assert_equal "reason_needed", refusal(:alex_next_sunday, by: :alex, note: "a" * 301)
      end
      cancel(:alex_next_sunday, by: :alex, note: "   ")
      assert_nil lessons(:alex_next_sunday).reload.cancellation.note
    end

    test "one lesson of a series: the series goes on" do
      cancel(:chloe_dec_19, by: :lisa)
      assert_equal "cancelled", lessons(:chloe_dec_19).reload.status
      assert_equal "active", chloe.reload.status
      assert_equal %w[confirmed confirmed], [ lessons(:chloe_today), lessons(:chloe_jan_2) ].map { _1.reload.status }
    end

    test "this and all future lessons ends the series; a lesson inside its window is still charged" do
      cancelled = cancel(:chloe_today, by: :lisa, scope: "all_later")
      assert_equal [ lessons(:chloe_today), lessons(:chloe_dec_19), lessons(:chloe_jan_2) ], cancelled
      assert_equal "cancelled", chloe.reload.status
      assert_equal [ true, false, false ], cancelled.map { _1.reload.cancellation.charged? }
      assert_equal %w[student student student], cancelled.map { _1.cancellation.reason }

      coach_told = Notification.find_by!(kind: "lesson_cancelled_by_student")
      assert_equal [ users(:daniel), chloe, "all_later" ], [ coach_told.user, coach_told.recurring_series, coach_told.data["scope"] ]
      assert_equal [ true, false, false ], coach_told.data["lessons"].map { _1["charged"] }
      student_told = Notification.find_by!(kind: "series_cancelled_by_student")
      assert_equal [ users(:lisa), chloe, 3 ], [ student_told.user, student_told.recurring_series, student_told.data["lessons"].size ]
    end

    test "all later from a later week leaves the earlier lessons booked" do
      cancel(:chloe_dec_19, by: :lisa, scope: "all_later")
      assert_equal %w[confirmed cancelled cancelled], %i[chloe_today chloe_dec_19 chloe_jan_2].map { lessons(_1).reload.status }
      assert_equal "cancelled", chloe.reload.status
    end

    test "a waiting reschedule request on the lesson lapses" do
      lesson = lessons(:alex_next_sunday)
      request = RescheduleRequest.create!(lesson: lesson, requested_by: users(:daniel), scope: "this_lesson", status: "waiting",
                                          new_starts_at: t("2026-12-14 10:00"), new_ends_at: t("2026-12-14 11:00"), created_at: now - 1.hour)
      cancel(:alex_next_sunday, by: :alex)
      assert_equal "lapsed", request.reload.status
    end

    test "sent again by the same person it changes nothing and answers with the same lessons; by anyone else it is refused" do
      first = cancel(:chloe_today, by: :lisa, scope: "all_later")
      assert_no_difference([ "Cancellation.count", "Notification.count" ]) do
        assert_equal first, cancel(:chloe_today, by: :lisa, scope: "all_later")
      end

      Cancellation.create!(lesson: lessons(:alex_next_sunday), reason: "coach", inside_window: false, cancelled_at: now)
      lessons(:alex_next_sunday).update!(status: "cancelled")
      assert_equal "not_cancellable", refusal(:alex_next_sunday, by: :alex)
    end

    test "after one lesson was cancelled, ending the weekly lesson from it is refused, not answered as done" do
      cancel(:chloe_dec_19, by: :lisa)
      assert_equal "not_cancellable", refusal(:chloe_dec_19, by: :lisa, scope: "all_later")
      assert_equal "active", chloe.reload.status
    end

    test "nothing is cancelled when it costs something else than the page said" do
      priya = lessons(:priya_next_sunday)
      code = assert_raises(::Requests::Refused) do
        CancelByStudent.new(users(:priya), priya, scope: "this_lesson", now: now, shown_cost: "0-0-0").call
      end.code
      assert_equal [ "cancel_cost_changed", "confirmed" ], [ code, priya.reload.status ]

      shown = Student::CancelPage.new(priya, scope: "this_lesson", now: now).shown_cost
      CancelByStudent.new(users(:priya), priya, scope: "this_lesson", now: now, shown_cost: shown).call
      assert_equal "cancelled", priya.reload.status
    end

    test "this and all future lessons: a day the page didn't list isn't cancelled" do
      first, later = lessons(:chloe_dec_19), lessons(:chloe_jan_2)
      shown = -> { Student::CancelPage.new(first.reload, scope: "all_later", now: now).shown_cost }
      press = ->(cost) { CancelByStudent.new(users(:lisa), Lesson.find(first.id), scope: "all_later", now: now, shown_cost: cost).call }
      said = ->(cost) { assert_raises(::Requests::Refused) { press.(cost) }.then { [ _1.code, _1.message ] } }
      changed = [ "cancel_cost_changed", "The lessons this cancels have changed, so nothing is cancelled yet. Check them and press again." ]

      old = shown.call
      later.update!(starts_at: t("2027-01-03 09:00"), ends_at: t("2027-01-03 10:00"))
      assert_equal changed, said.(old)
      assert_equal [ "active", "confirmed" ], [ chloe.reload.status, later.reload.status ]

      press.(shown.call)
      assert_equal [ "cancelled", "cancelled" ], [ chloe.reload.status, later.reload.status ]
    end

    test "less credit comes back than the page said: nothing is cancelled" do
      lesson = lessons(:chloe_dec_19)
      shown = Student::CancelPage.new(lesson, scope: "this_lesson", now: now).shown_cost
      lesson.update!(reserved_credit_minutes: 30)
      assert_raises(::Requests::Refused) { CancelByStudent.new(users(:lisa), lesson, scope: "this_lesson", now: now, shown_cost: shown).call }
      assert_equal "confirmed", lesson.reload.status
    end

    test "a page from before the days were compared cancels as before" do
      CancelByStudent.new(users(:lisa), lessons(:chloe_dec_19), scope: "all_later", now: now, shown_cost: "0-0-0").call
      assert_equal "cancelled", chloe.reload.status
    end

    test "a lesson the coach made longer since the page was opened costs more, on the card or in credit: nothing is cancelled" do
      { priya_next_sunday: 0, chloe_today: 90 }.each do |fixture, credit|
        lesson = lessons(fixture)
        shown = Student::CancelPage.new(lesson, scope: "this_lesson", now: now).shown_cost
        lesson.update_columns(ends_at: lesson.starts_at + 90.minutes, reserved_credit_minutes: credit)
        code = assert_raises(::Requests::Refused) do
          CancelByStudent.new(lesson.payer, Lesson.find(lesson.id), scope: "this_lesson", now: now, shown_cost: shown).call
        end.code
        assert_equal [ "cancel_cost_changed", "confirmed" ], [ code, lesson.reload.status ], fixture
      end
    end

    test "a page left open while the weekly lesson was stopped: moving or cancelling them all says it is already cancelled" do
      lesson = lessons(:chloe_dec_19)
      CancelByStudent.new(lesson.payer, lesson, scope: "all_later", now: now).call
      said = lambda do |&press|
        assert_raises(::Requests::Refused, &press).message
      end
      already = "This lesson is already cancelled."
      assert_equal already, said.call { CancelByStudent.check!(lesson.reload, scope: "all_later", now: now) }
      assert_equal already, said.call { CancelByCoach.check!(lesson, scope: "all_later", now: now) }
      time = t("2026-12-20 09:00")
      assert_equal already, said.call { Reschedules::Ask.new(lesson.payer, lesson, times: [ time ], scope: "all_later", now: now).call }
      assert_equal already, said.call { Reschedules::Propose.new(lesson.coach_profile, lesson, starts_at: time, scope: "all_later", now: now).call }
    end

    test "refused: a started lesson, a lesson that isn't booked, all later without a series" do
      assert_no_difference([ "Cancellation.count", "Notification.count" ]) do
        assert_equal "not_cancellable", refusal(:priya_next_sunday, by: :priya, now: t("2026-12-13 08:00"))
        assert_equal "not_cancellable", refusal(:priya_request, by: :priya)
        assert_equal "invalid_scope", refusal(:priya_next_sunday, by: :priya, scope: "all_later")
        assert_equal "invalid_scope", refusal(:priya_next_sunday, by: :priya, scope: "everything")
      end
    end

    test "only the person who pays can cancel as the student" do
      assert_raises(ArgumentError) { cancel(:alex_next_sunday, by: :priya) }
      assert_equal "confirmed", lessons(:alex_next_sunday).reload.status
    end
  end
end
