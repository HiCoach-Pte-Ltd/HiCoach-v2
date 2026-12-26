require "test_helper"

# Daniel agrees to Lisa's weather report on Chloe's lesson, today 11:00 am to 12:00 pm, or says no;
# unanswered an hour after the lesson, it is accepted (spec, "Weather reports, coach no-show and
# contests", Joshua, 10 Dec 2026).
module Weather
  class AnswerStudentReportTest < ActiveSupport::TestCase
    def lesson = lessons(:chloe_today)

    def report(stopped_at = nil, now:)
      StudentReport.new(users(:lisa), lesson, stopped_at: stopped_at, now: now).call
    end

    def answer(agree, now:, by: users(:daniel))
      AnswerStudentReport.new(lesson, agree: agree, now: now, by: by).call
    end

    def told(kind) = Notification.where(kind: kind).map { [ _1.user, _1.data ] }

    test "agreed before the start, the lesson is cancelled for weather and Lisa is told" do
      report(now: t("2026-12-12 10:00"))
      r = answer(true, now: t("2026-12-12 10:10"))
      assert_equal [ "accepted", t("2026-12-12 10:10"), users(:daniel) ], [ r.status, r.answered_at, r.answered_by ]
      lesson.reload
      assert_equal "cancelled", lesson.status
      c = lesson.cancellation
      assert_equal [ "weather", users(:daniel), true, 60 ], [ c.reason, c.cancelled_by, c.charged?, c.rules_credit_back_minutes ]
      assert_equal 0, coach_profiles(:daniel).penalty_points.count
      assert_nil lesson.weather_report
      assert_equal [ [ users(:lisa), { "stopped_at" => nil, "answered" => true } ] ], told("weather_report_accepted")
    end

    test "the notices say what the card pays and the page keeps saying it until it is charged" do
      with_payments do
        lesson.credit_uses.delete_all
        lesson.update!(weather_step_minutes: WeatherReport::WHOLE_LESSON, reserved_credit_minutes: 0)
        payment = CardPayment.create!(lesson: lesson, payer: users(:lisa), payment_card: give_card(users(:lisa)), amount_cents: 8000, status: "held", intent_id: "int_rain")
        travel_to t("2026-12-12 11:20")
        report(t("2026-12-12 11:20"), now: Time.current)
        answer(true, now: Time.current)
        notice = Push::Words.for(Notification.find_by!(kind: "weather_report_accepted", user: users(:lisa))).body
        stopped = "Weather stopped play at 11:20 am. The whole lesson counts as played."
        assert_equal "Daniel agreed to the weather report for Chloe's lesson on Sat 12 Dec. #{stopped} S$80 is charged to your card when the lesson ends.", notice
        page = -> { Student::LessonPage.new(Lesson.find(lesson.id), users(:lisa), now: Time.current) }
        assert_equal "S$80 is held on your card, not taken. It is charged when the lesson ends.", page.call.intro
        assert_equal stopped, page.call.weather_line

        travel_to t("2026-12-12 12:00")
        assert_nil page.call.intro, "from its end the Payment row says it"
        assert_equal "#{stopped} S$80 is charged to your card.", page.call.weather_line(charge: true), "accepted after the end"
        payment.update!(status: "charged", charged_cents: 8000)
        assert_equal "#{stopped} S$80 was charged to your card.", page.call.weather_line(charge: true)
        payment.update!(status: "released", charged_cents: nil)
        assert_equal stopped, page.call.weather_line(charge: true), "nothing held or taken, so nothing is said of a charge"
      end
    end

    test "with a part of it paid with credit, each part is said, and what comes back after it" do
      with_payments do
        travel_to t("2026-12-12 09:20")
        give_credit(users(:marcus), 30)
        half = create_confirmed(learner: :marcus, starts_at: t("2026-12-12 09:00"), ends_at: t("2026-12-12 10:00"), reserved_credit_minutes: 30)
        CardPayment.create!(lesson: half, payer: users(:marcus), payment_card: give_card(users(:marcus)), amount_cents: 4000, status: "held", intent_id: "int_half")
        Report.new(coach_profiles(:daniel), half, stopped_at: t("2026-12-12 09:20"), now: Time.current).call
        assert_equal "Daniel reported that weather stopped play at 9:20 am in your lesson on Sat 12 Dec: 30 min played. " \
                     "30 min of credit is used and S$40 is charged to your card when the lesson ends. 30 min of credit comes back for booked or new lessons with Daniel.",
                     Push::Words.for(Notification.find_by!(kind: "weather_reported", lesson: half)).body
      end
    end

    test "agreed before the start, a request to move the lesson has nothing left to move and closes" do
      move = RescheduleRequest.create!(lesson: lesson, requested_by: users(:lisa), scope: "this_lesson",
                                       new_starts_at: t("2026-12-13 14:00"), new_ends_at: t("2026-12-13 15:00"))
      report(now: t("2026-12-12 10:00"))
      answer(true, now: t("2026-12-12 10:10"))
      assert_equal [ "cancelled", "lapsed" ], [ lesson.reload.status, move.reload.status ]
    end

    test "agreed during the lesson, it records weather stopping play at the time Lisa picked" do
      report(t("2026-12-12 11:20"), now: t("2026-12-12 11:25"))
      answer(true, now: t("2026-12-12 11:40"))
      w = lesson.reload.weather_report
      assert_equal [ t("2026-12-12 11:20"), 30, 30, 15 ], [ w.stopped_at, w.played_minutes, w.unplayed_minutes, w.step_minutes ]
      assert_equal [ users(:lisa), t("2026-12-12 11:25") ], [ w.reported_by, w.reported_at ]
      assert_equal "confirmed", lesson.status
      assert_nil lesson.cancellation
    end

    test "a report made before the start and agreed after it gives the whole lesson back" do
      report(now: t("2026-12-12 10:30"))
      answer(true, now: t("2026-12-12 11:05"))
      w = lesson.reload.weather_report
      assert_equal [ t("2026-12-12 11:00"), 0, 60 ], [ w.stopped_at, w.played_minutes, w.unplayed_minutes ]
      assert_equal "confirmed", lesson.status
    end

    test "said no, nothing changes and Lisa is told" do
      report(t("2026-12-12 11:20"), now: t("2026-12-12 11:25"))
      r = answer(false, now: t("2026-12-12 11:30"))
      assert_equal [ "declined", users(:daniel) ], [ r.status, r.answered_by ]
      assert_nil lesson.reload.weather_report
      assert_equal "confirmed", lesson.status
      assert_equal [ [ users(:lisa), { "stopped_at" => "2026-12-12T11:20:00+08:00", "answered" => true } ] ],
                   told("weather_report_declined")
    end

    test "a second answer is refused and changes nothing" do
      report(t("2026-12-12 11:20"), now: t("2026-12-12 11:25"))
      answer(false, now: t("2026-12-12 11:30"))
      code = assert_raises(Requests::Refused) { answer(true, now: t("2026-12-12 11:35")) }.code
      assert_equal "not_waiting", code
      assert_nil lesson.reload.weather_report
    end

    test "with no report there is nothing to answer" do
      assert_equal "not_waiting", assert_raises(Requests::Refused) { answer(true, now: t("2026-12-12 11:35")) }.code
    end

    test "a lesson cancelled another way while the report waited is left as it is" do
      report(now: t("2026-12-12 10:00"))
      Lessons::CancelByCoach.new(coach_profiles(:daniel), lesson, reason: "other", scope: "this_lesson", now: t("2026-12-12 10:05")).call
      r = answer(true, now: t("2026-12-12 10:10"))
      assert_equal "closed", r.status
      assert_equal "coach", lesson.reload.cancellation.reason
      assert_empty told("weather_report_accepted")
    end

    test "unanswered an hour after the lesson's end, the report is accepted with no one answering" do
      report(t("2026-12-12 11:20"), now: t("2026-12-12 11:25"))
      assert_empty AcceptUnanswered.new(now: t("2026-12-12 12:59")).call
      accepted = AcceptUnanswered.new(now: t("2026-12-12 13:00")).call
      assert_equal 1, accepted.size
      assert_equal [ "accepted", nil ], [ accepted.first.status, accepted.first.answered_by ]
      assert_equal 30, lesson.reload.weather_report.unplayed_minutes
      assert_equal [ [ users(:lisa), { "stopped_at" => "2026-12-12T11:20:00+08:00", "answered" => false } ] ],
                   told("weather_report_accepted")
      assert_empty AcceptUnanswered.new(now: t("2026-12-12 13:05")).call
    end

    test "a report that can't be accepted is reported to staff, and the next one is accepted all the same" do
      other = create_confirmed(learner: :sarah_koh, coach_profile: coach_profiles(:mei), starts_at: lesson.starts_at, ends_at: lesson.ends_at)
      [ lesson, other ].each { StudentReport.new(_1.payer, _1, stopped_at: t("2026-12-12 11:20"), now: t("2026-12-12 11:25")).call }
      answers = AnswerStudentReport.method(:new)
      # Whichever of the two is read first fails.
      failed = nil
      failing = ->(about, **with) { failed ||= about; about == failed ? raise(KeyError) : answers.call(about, **with) }

      accepted = nil
      reports = AnswerStudentReport.stub(:new, failing) do
        capture_error_reports(KeyError) { accepted = AcceptUnanswered.new(now: t("2026-12-12 13:00")).call }
      end
      assert_equal [ [ lesson, other ] - [ failed ], [ "Lesson #{failed.id}" ] ],
                   [ accepted.map(&:lesson), reports.map { _1.context[:weather_report_not_accepted] } ]
      assert_equal [ failed ], AcceptUnanswered.new(now: t("2026-12-12 13:01")).call.map(&:lesson), "and it is tried again a minute later"
    end
  end
end
