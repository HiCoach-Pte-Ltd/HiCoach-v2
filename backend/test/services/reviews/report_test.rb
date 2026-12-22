require "test_helper"
require Rails.root.join("test/support/review_world")

# Daniel, or a student who read it, asks HiCoach to look at a review (spec, "Find a coach, 14 Dec 2026" and
# "Reporting a review or a coach's profile"). Which review is theirs to report is the caller's check
# (Api::V1::Coach::ReviewsController, Student::Reports).
class Reviews::ReportTest < ActiveSupport::TestCase
  include ReviewWorld

  NOW = ActiveSupport::TimeZone["Asia/Singapore"].parse("2026-12-14 10:00")

  setup { travel_to NOW }

  def daniel = coach_profiles(:daniel)
  def review = @review ||= make_review(daniel, stars: 1, words: "Rude.")
  def staff = users(:marcus)

  def report(reason: "Not true, we never met.", at: Time.current, by: users(:daniel))
    Reviews::Report.call(review: review, reporter: by, reason: reason, now: at)
  end

  def refused(&)
    error = assert_raises(Requests::Refused, &)
    assert_equal [ "review_reason", 422 ], [ error.code, error.http_status ]
    error
  end

  test "the report is kept with who sent it, the reason and when, open, and the coach reads one line" do
    reported = report
    row = ReviewReport.find(reported.report.id)
    assert_equal [ review.id, users(:daniel).id, "Not true, we never met.", NOW, nil, nil, nil ],
                 [ row.review_id, row.reporter_id, row.reason, row.created_at, row.handled_at, row.handled_by_id, row.outcome ]
    assert_equal "Thanks. HiCoach will look at this review.", reported.line
  end

  test "the reason is optional, trimmed, and 300 characters are kept while 301 are refused" do
    assert_nil report(reason: nil).report.reason
    ReviewReport.delete_all
    assert_nil report(reason: "  \n ").report.reason
    ReviewReport.delete_all
    assert_equal "Fake.", report(reason: "  Fake.\r\n").report.reason
    ReviewReport.delete_all
    assert_equal 300, report(reason: "é" * 300).report.reason.length
    ReviewReport.delete_all

    assert_equal "Keep the reason to 300 characters.", refused { report(reason: "a" * 301) }.message
    refused { report(reason: 5) }
    assert_equal 0, ReviewReport.count
  end

  test "the same report twice, or another while the first is open, keeps one report, the first" do
    first = report.report
    again = report(reason: "Also late.", at: NOW + 1.hour).report
    assert_equal first.id, again.id
    assert_equal [ "Not true, we never met." ], ReviewReport.where(review: review).pluck(:reason)
  end

  test "two sent at once keep one open report: the unique index decides" do
    report
    assert_raises(ActiveRecord::RecordNotUnique) { ReviewReport.create!(review: review, reporter: users(:daniel)) }
  end

  test "each person has their own open report of a review, and staff leaving one leaves them all" do
    mine = report.report
    lisas = report(by: users(:lisa), reason: "Rude words.").report
    assert_equal [ users(:daniel), users(:lisa) ], [ mine, lisas ].map(&:reporter)

    Reviews::Leave.call(report: lisas, staff: staff, now: NOW + 1.hour)
    assert_equal [ [ NOW + 1.hour, staff.id, "left" ] ] * 2, [ mine, lisas ].map { _1.reload.values_at(:handled_at, :handled_by_id, :outcome) }

    # A closed report pressed again from an older page closes nothing that came in since.
    later = report(at: NOW + 2.hours).report
    Reviews::Leave.call(report: lisas, staff: staff, now: NOW + 3.hours)
    assert_nil later.reload.handled_at
  end

  test "a review staff already hid stores nothing, and the coach reads the same line" do
    Reviews::Hide.call(review: review, staff: staff, reason: "Abuse", now: NOW)
    reported = report
    assert_nil reported.report
    assert_equal "Thanks. HiCoach will look at this review.", reported.line
    assert_equal 0, ReviewReport.count
  end

  test "once staff left the report, a new one opens" do
    first = report.report
    Reviews::Leave.call(report: first, staff: staff, now: NOW)
    second = report(at: NOW + 1.day).report
    assert_not_equal first.id, second.id
    assert_equal [ [ first.id, "left" ], [ second.id, nil ] ], ReviewReport.where(review: review).order(:created_at).pluck(:id, :outcome)
  end

  test "the author can still delete a reported review, and its report goes with it" do
    report
    assert Reviews::Delete.call(author: review.author, coach: daniel)
    assert_equal 0, ReviewReport.count
  end
end
