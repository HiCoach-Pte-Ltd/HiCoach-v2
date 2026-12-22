require "test_helper"
require Rails.root.join("test/support/review_world")

# Staff hide a review, show it again, or leave a coach's report (spec, "Find a coach, 14 Dec 2026"; the
# admin panel's screens are piece 5b's). Who, when and why are kept.
class Reviews::ModerationTest < ActiveSupport::TestCase
  include ReviewWorld

  NOW = ActiveSupport::TimeZone["Asia/Singapore"].parse("2026-12-14 10:00")

  setup { travel_to NOW }

  def daniel = coach_profiles(:daniel)
  def staff = users(:marcus)
  def review = @review ||= make_review(daniel, name: "Ben Ong", stars: 1, words: "Rude.", at: t("2026-12-12 09:00"))
  def hide(reason: "Insults the coach.", at: NOW, who: staff) = Reviews::Hide.call(review: review, staff: who, reason: reason, now: at)
  def open_report = Reviews::Report.call(review: review, reporter: users(:daniel), reason: nil, now: NOW).report
  def shown = Reviews::Shown.list(daniel, now: Time.current, limit: 5)

  def refused(&)
    error = assert_raises(Requests::Refused, &)
    assert_equal [ "review_reason", 422 ], [ error.code, error.http_status ]
    error.message
  end

  test "hiding keeps who, when and why on the review and in its record, and takes it out of the rating and the list at once" do
    review
    make_review(daniel, stars: 5)
    assert_equal "3.0 (2 reviews)", Reviews::Rating.for(daniel).line

    hide
    row = Review.find(review.id)
    assert_equal [ NOW, staff.id, "Insults the coach." ], [ row.hidden_at, row.hidden_by_id, row.hidden_reason ]
    assert_equal t("2026-12-12 09:00"), row.updated_at, "the day it was last changed is still its author's"
    assert_equal [ [ "hidden", staff.id, "Insults the coach.", NOW ] ], row.moderations.pluck(:action, :staff_id, :reason, :created_at)
    assert_equal "5.0 (1 review)", Reviews::Rating.for(daniel).line
    assert_equal [ "Ana L." ], shown.map(&:author)
  end

  test "hiding needs a reason of up to 300 characters" do
    assert_equal "Type why the review is hidden.", refused { hide(reason: nil) }
    assert_equal "Type why the review is hidden.", refused { hide(reason: "   ") }
    assert_equal "Keep the reason to 300 characters.", refused { hide(reason: "a" * 301) }
    assert_not review.reload.hidden?
    assert_equal 0, ReviewModeration.count
  end

  test "hiding closes the open report as hidden, by whom and when" do
    report = open_report
    hide
    assert_equal [ NOW, staff.id, "hidden" ], report.reload.values_at(:handled_at, :handled_by_id, :outcome)
  end

  test "hiding a hidden review again changes nothing" do
    hide
    hide(reason: "Second look.", at: NOW + 1.hour, who: users(:daniel))
    assert_equal [ NOW, staff.id, "Insults the coach." ], review.reload.values_at(:hidden_at, :hidden_by_id, :hidden_reason)
    assert_equal 1, ReviewModeration.count
  end

  test "showing again clears the hiding from the review, keeps both in its record, and it is back at once" do
    hide
    Reviews::Show.call(review: review, staff: users(:daniel), now: NOW + 2.hours)
    row = Review.find(review.id)
    assert_equal [ nil, nil, nil ], [ row.hidden_at, row.hidden_by_id, row.hidden_reason ]
    assert_equal t("2026-12-12 09:00"), row.updated_at
    assert_equal [ [ "hidden", staff.id, "Insults the coach.", NOW ], [ "shown", users(:daniel).id, nil, NOW + 2.hours ] ],
                 row.moderations.order(:created_at).pluck(:action, :staff_id, :reason, :created_at)
    assert_equal [ "Ben O." ], shown.map(&:author)
    assert_equal "1.0 (1 review)", Reviews::Rating.for(daniel).line
  end

  test "the record is kept by author and coach, and goes only when the author's login or the coach does" do
    hide
    assert_equal [ [ review.author_id, daniel.id ] ], ReviewModeration.pluck(:author_id, :coach_profile_id)

    review.author.destroy!
    assert_not Review.exists?(review.id)
    assert_equal 0, ReviewModeration.count
  end

  test "showing a review that isn't hidden changes nothing" do
    Reviews::Show.call(review: review, staff: staff, now: NOW)
    assert_equal 0, ReviewModeration.count
  end

  test "leaving a report closes it as left, by whom and when, and the review keeps showing" do
    report = open_report
    Reviews::Leave.call(report: report, staff: staff, now: NOW + 1.hour)
    assert_equal [ NOW + 1.hour, staff.id, "left" ], report.reload.values_at(:handled_at, :handled_by_id, :outcome)
    assert_equal [ "Ben O." ], shown.map(&:author)

    Reviews::Leave.call(report: report, staff: users(:daniel), now: NOW + 2.hours)
    assert_equal [ NOW + 1.hour, staff.id ], report.reload.values_at(:handled_at, :handled_by_id), "a closed report stays as it was closed"
  end
end
