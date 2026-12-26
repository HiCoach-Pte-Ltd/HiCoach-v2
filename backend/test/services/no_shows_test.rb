require "test_helper"

# Lisa reports that Daniel didn't show up for Chloe's lesson, today 11:00 am to 12:00 pm; Daniel
# answers until midnight, Lisa can take it back, and unanswered it is settled for her (spec, "Weather
# reports, coach no-show and contests", Joshua, 10 Dec 2026).
class NoShowsTest < ActiveSupport::TestCase
  def lesson = lessons(:chloe_today)
  def daniel = users(:daniel)

  def report(at: "2026-12-12 11:12", on: lesson, by: :lisa)
    NoShows::Report.new(users(by), on, now: t(at)).call
  end

  def answer(agree, at: "2026-12-12 11:20", by: daniel)
    NoShows::Answer.new(lesson, agree: agree, now: t(at), by: by).call
  end

  def told(kind) = Notification.where(kind: kind).map { [ _1.user, _1.data ] }
  def refusal(&) = assert_raises(Requests::Refused, &).code

  test "Lisa reports it and Daniel is told, with until when he can answer" do
    r = report
    assert_equal [ "waiting", users(:lisa), t("2026-12-12 11:12") ], [ r.status, r.reported_by, r.reported_at ]
    assert_equal [ [ daniel, { "answer_by" => "2026-12-13T00:00:00+08:00" } ] ], told("no_show_reported")
    assert_equal "confirmed", lesson.reload.status
  end

  test "it can be reported from 10 minutes in until the end, once" do
    assert_equal [ false, true, true, false ], %w[11:09 11:10 11:59 12:00].map { NoShows::Report.open?(lesson, now: t("2026-12-12 #{_1}")) }
    assert_equal("not_reportable", refusal { report(at: "2026-12-12 11:09") })
    report
    assert_equal("not_reportable", refusal { report(at: "2026-12-12 11:13") })
  end

  test "a lesson that ends near midnight leaves an hour to answer" do
    late = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-12 22:45"), ends_at: t("2026-12-12 23:45"))
    r = NoShowReport.new(lesson: late, reported_at: t("2026-12-12 23:00"))
    assert_equal [ t("2026-12-13 00:45"), "Sun 13 Dec, 12:45 am" ], [ r.answer_by, r.answer_by_words ]
    assert_equal [ t("2026-12-13 00:00"), "midnight" ], [ NoShowReport.new(lesson: lesson).answer_by, NoShowReport.new(lesson: lesson).answer_by_words ]
  end

  test "agreed, the lesson is cancelled, nothing is charged and there is no penalty point" do
    report
    r = answer(true)
    assert_equal [ "accepted", daniel, t("2026-12-12 11:20") ], [ r.status, r.answered_by, r.answered_at ]
    c = lesson.reload.cancellation
    assert_equal [ "cancelled", "coach_no_show", users(:lisa), false ], [ lesson.status, c.reason, c.cancelled_by, c.charged? ]
    assert_not c.late?
    assert_equal 0, c.rules_credit_back_minutes
    assert_equal 0, coach_profiles(:daniel).penalty_points.count
    assert_equal [ [ users(:lisa), { "answered" => true } ] ], told("no_show_accepted")
  end

  test "Daniel was there: the lesson stays and Lisa is told" do
    report
    assert_equal "declined", answer(false).status
    assert_equal "confirmed", lesson.reload.status
    assert_nil lesson.cancellation
    assert_equal [ [ users(:lisa), { "answered" => true } ] ], told("no_show_declined")
    assert_equal("not_waiting", refusal { answer(true, at: "2026-12-12 11:25") })
    assert_equal("not_reportable", refusal { report(at: "2026-12-12 11:30") })
  end

  test "Lisa takes it back when Daniel comes late, and can report again" do
    report
    NoShows::TakeBack.new(lesson, by: users(:lisa), now: t("2026-12-12 11:14")).call
    assert_equal "withdrawn", lesson.reload.no_show_report.status
    assert_equal [ [ daniel, {} ] ], told("no_show_withdrawn")
    NoShows::TakeBack.new(lesson, by: users(:lisa), now: t("2026-12-12 11:15")).call
    assert_equal [ 1, t("2026-12-12 11:14") ], [ told("no_show_withdrawn").size, lesson.no_show_report.reload.answered_at ]
    assert_equal("not_waiting", refusal { answer(true) })

    again = report(at: "2026-12-12 11:30")
    assert_equal [ "waiting", t("2026-12-12 11:30"), nil ], [ again.status, again.reported_at, again.answered_at ]
    assert_equal 1, NoShowReport.count
  end

  test "unanswered at midnight it is settled for Lisa, and Daniel is told too" do
    report
    assert_empty NoShows::AcceptUnanswered.new(now: t("2026-12-12 23:59")).call
    r = NoShows::AcceptUnanswered.new(now: t("2026-12-13 00:00")).call.sole
    assert_equal [ "accepted", nil ], [ r.status, r.answered_by ]
    assert_equal [ "cancelled", "coach_no_show" ], [ lesson.reload.status, lesson.cancellation.reason ]
    assert_equal [ daniel, users(:lisa) ].sort_by(&:id), told("no_show_accepted").map(&:first).sort_by(&:id)
    assert_equal [ { "answered" => false } ], told("no_show_accepted").map(&:last).uniq
    assert_empty NoShows::AcceptUnanswered.new(now: t("2026-12-13 00:01")).call
  end

  test "staff's history says who settled it: Daniel, who agreed, or HiCoach when nobody answered, never Lisa" do
    step = -> { Admin::LessonTimeline.new(lesson.reload).rows.select { _1.what.start_with?("Cancelled") }.map { [ _1.what, _1.who ] } }
    report
    Lesson.transaction do
      answer(true)
      assert_equal [ [ "Cancelled (the coach didn't show up)", daniel.name ] ], step.call
      raise ActiveRecord::Rollback
    end
    NoShows::AcceptUnanswered.new(now: t("2026-12-13 00:00")).call
    assert_equal [ [ "Cancelled (the coach didn't show up: nobody answered in time)", "HiCoach" ] ], step.call
  end

  test "a report that can't be settled is reported to staff, and the next one is settled all the same" do
    other = create_confirmed(learner: :sarah_koh, coach_profile: coach_profiles(:mei), starts_at: lesson.starts_at, ends_at: lesson.ends_at)
    report
    NoShows::Report.new(users(:sarah_koh), other, now: t("2026-12-12 11:12")).call
    answers = NoShows::Answer.method(:new)
    # Whichever of the two is read first fails.
    failed = nil
    failing = ->(about, **with) { failed ||= about; about == failed ? raise(KeyError) : answers.call(about, **with) }

    settled = nil
    reports = NoShows::Answer.stub(:new, failing) do
      capture_error_reports(KeyError) { settled = NoShows::AcceptUnanswered.new(now: t("2026-12-13 00:00")).call }
    end
    assert_equal [ [ lesson, other ] - [ failed ], [ "Lesson #{failed.id}" ] ],
                 [ settled.map(&:lesson), reports.map { _1.context[:no_show_report_not_accepted] } ]
    assert_equal [ failed ], NoShows::AcceptUnanswered.new(now: t("2026-12-13 00:01")).call.map(&:lesson), "and it is tried again a minute later"
  end

  test "a lesson cancelled another way while it waited is left as it is" do
    report
    Cancellation.create!(lesson: lesson, reason: "coach", inside_window: true, cancelled_at: t("2026-12-12 11:15"), cancelled_by: daniel)
    lesson.update!(status: "cancelled")
    assert_equal "closed", answer(true).status
    assert_equal "coach", lesson.reload.cancellation.reason
    assert_empty told("no_show_accepted")
  end

  test "while it waits nobody reports weather, and Daniel can't give credit back for the lesson" do
    report
    assert_not Weather::StudentReport.open?(lesson.reload, now: t("2026-12-12 11:20"))
    refused = assert_raises(Requests::Refused) { Weather.check_open!(lesson, now: t("2026-12-12 11:20")) }
    assert_equal [ "not_reportable", "Your student reported that you didn't show up. Answer that report first." ], [ refused.code, refused.message ]
    assert_nil CreditRefund.for(lesson, now: t("2026-12-12 12:30"))
    refused = assert_raises(Requests::Refused) { Waivers::Set.new(coach_profiles(:daniel), lesson, minutes: 60, now: t("2026-12-12 12:30")).call }
    assert_equal [ "not_waivable", "Your student reported that you didn't show up. Answer that report first." ], [ refused.code, refused.message ]
    answer(false)
    assert Weather::StudentReport.open?(lesson.reload, now: t("2026-12-12 11:20"))
    assert CreditRefund.for(lesson, now: t("2026-12-12 12:30"))
  end

  # Credit given on top of a report that is then accepted came to more than the lesson: 1 hour from Daniel and 1 hour for the rain.
  test "while a report of rain waits Daniel can't give credit back either, so the lesson never gives back more than it lasted" do
    Weather::StudentReport.new(users(:lisa), lesson, stopped_at: nil, now: t("2026-12-12 10:00")).call
    after = t("2026-12-12 12:30")
    refused = assert_raises(Requests::Refused) { Waivers::Set.new(coach_profiles(:daniel), lesson, minutes: 60, now: after).call }
    assert_equal [ "not_waivable", "Your student has already reported the weather. Answer that report instead." ], [ refused.code, refused.message ]
    Weather::AnswerStudentReport.new(lesson, agree: true, now: after, by: daniel).call
    assert_equal lesson.duration_minutes, CreditBatch.where(lesson: lesson).sum(:minutes)
  end

  # Sent in the lesson's last second, and it waited for Daniel's lock while he gave the credit.
  test "once Daniel gave credit back, a report sent before the end is refused, of rain and of a no-show" do
    lesson.update!(ends_at: t("2026-12-12 12:00"))
    Waivers::Set.new(coach_profiles(:daniel), lesson, minutes: 60, now: t("2026-12-12 12:00")).call
    sent = t("2026-12-12 11:59:59")
    assert_equal "not_reportable", refusal { Weather::StudentReport.new(users(:lisa), lesson, stopped_at: t("2026-12-12 11:10"), now: sent).call }
    assert_equal "not_reportable", refusal { NoShows::Report.new(users(:lisa), lesson, now: sent).call }
    assert_equal 60, CreditBatch.where(lesson: lesson).sum(:minutes)
  end

  test "once Daniel said no to a report of rain, he can give credit back" do
    Weather::StudentReport.new(users(:lisa), lesson, stopped_at: nil, now: t("2026-12-12 10:00")).call
    Weather::AnswerStudentReport.new(lesson, agree: false, now: t("2026-12-12 12:30"), by: daniel).call
    assert CreditRefund.for(lesson.reload, now: t("2026-12-12 12:31"))
  end

  test "not while weather waits or stopped the lesson, but yes after Daniel said no to weather" do
    Weather::StudentReport.new(users(:lisa), lesson, stopped_at: nil, now: t("2026-12-12 10:00")).call
    assert_not NoShows::Report.open?(lesson.reload, now: t("2026-12-12 11:15"))
    Weather::AnswerStudentReport.new(lesson, agree: false, now: t("2026-12-12 10:30"), by: daniel).call
    assert NoShows::Report.open?(lesson.reload, now: t("2026-12-12 11:15"))
    Weather::Report.new(coach_profiles(:daniel), lesson, stopped_at: t("2026-12-12 11:10"), now: t("2026-12-12 11:12")).call
    assert_not NoShows::Report.open?(lesson.reload, now: t("2026-12-12 11:15"))
  end

  test "reserved credit goes back when the lesson is cancelled" do
    batch = give_credit(users(:sarah_koh), 60)
    booked = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
    Credits::Settle.new(booked, now: t("2026-12-12 08:45")).call
    assert_equal 0, batch.reload.left_minutes
    report(at: "2026-12-15 10:15", on: booked, by: :sarah_koh)
    NoShows::AcceptUnanswered.new(now: t("2026-12-16 00:00")).call
    assert_equal 60, batch.reload.left_minutes
  end
end
