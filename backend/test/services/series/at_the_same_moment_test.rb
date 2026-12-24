require "test_helper"
require "support/at_once"

# Two things at the same moment that touch a whole weekly lesson. As AtTheSameMomentTest: each has read what there is
# and waits for the coach's lock, and acts on what the ones before it left.
#
# Every pair of what can happen to it (Books#a_weekly_lesson), and until its lessons are over and paid for:
# test/slow/at_the_same_moment.rb, "a weekly lesson".
class WeeklyLessonAtTheSameMomentTest < ActiveSupport::TestCase
  include AtOnce

  setup do
    @acts = a_weekly_lesson
    # Thursdays are made until 28 January; the next run makes 4 February.
    travel_to t("2027-01-12 09:00")
  end

  def happen(*names) = at_once(*names.map { @acts.fetch(_1) })
  def series = RecurringSeries.find_by!(payer: @ann)
  def booked = series.lessons.where(status: "confirmed", starts_at: now..).order(:starts_at).map { _1.starts_at.strftime("%-d %b %H:%M") }

  def assert_weeks_right
    assert_empty wrong_weeks(now) + twice_booked + wrong_credit + wrong_notices
  end

  test "moved for good as a week is skipped and the next weeks are made: the weeks left are all at the new time" do
    assert_equal [ :done ] * 3, happen("the coach skips a week", "Ann accepts the new time for all", "four weeks ahead")
    assert_equal [ "14 Jan 15:00", "28 Jan 15:00", "4 Feb 15:00" ], booked
    assert_weeks_right
  end

  test "moved for good as another student asks for one of the new times: only the weekly lesson gets it" do
    assert_equal [ :done ], happen("Ann accepts the new time for all", "Ben books the new time").grep(Symbol)
    assert_empty Lesson.where(payer: @ben)
    assert_weeks_right
  end

  test "ended by the student as she accepts the new time and the next weeks are made: it ends, with no lesson left" do
    assert_equal [ :done, Copy.refusal("not_waiting"), :done ].tally, happen("Ann ends it", "Ann accepts the new time for all", "four weeks ahead").tally
    assert_equal [ "cancelled", [] ], [ series.status, booked ]
    assert_weeks_right
  end

  test "ended by the student and the coach at once: it ends once" do
    assert_equal [ :done ], happen("Ann ends it", "the coach ends it").grep(Symbol)
    assert_equal [ "cancelled", [] ], [ series.status, booked ]
    assert_equal [ "student" ], Cancellation.distinct.pluck(:reason)
    assert_weeks_right
  end

  test "both go on holiday as the next weeks are made: each week is off once, and she loses no credit" do
    assert_equal [ :done ] * 3, happen("the coach goes on holiday", "Ann goes on holiday", "four weeks ahead")
    assert_equal [ "14 Jan 10:00" ], booked
    assert_equal 5 * 60 - 2 * 60, CreditBatch.sole.left_minutes
    assert_weeks_right
  end

  test "the last hour of her package goes to the week just made or to the lesson she asks for, and the package renews once" do
    renews = -> { RenewPackageJob.perform_now(PackagePurchase.order(:created_at).first.id) }
    assert_equal [ :done, :done ], at_once(@acts.fetch("four weeks ahead"), -> { ask(ann, "2027-01-13 17:00") })
    assert_equal [ 60 ], Lesson.where(starts_at: [ t("2027-02-04 10:00"), t("2027-01-13 17:00") ]).pluck(:reserved_credit_minutes).uniq - [ 0 ]
    assert_equal [ :done, :done ], at_once(renews, renews)
    assert_equal [ 40_000, 40_000 ], @bank.captured.map(&:last)
    assert_weeks_right
  end

  test "her account is switched off as she accepts the new time and the next weeks are made: nothing stays booked" do
    happen("Ann accepts the new time for all", "Ann's account is switched off", "four weeks ahead")
    LapseRequestsJob.perform_now
    assert_equal [ "cancelled", [] ], [ series.status, booked ]
    assert_weeks_right
  end
end
