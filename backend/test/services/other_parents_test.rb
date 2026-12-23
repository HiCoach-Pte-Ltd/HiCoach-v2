require "test_helper"

# What a child's other parent is told (questions Q28 and P28, wait for Joshua). Sat 12 Dec 2026, 8:45 am: Lisa pays for
# Chloe's Saturday 11:00 am lessons with Daniel (today, Sat 19 Dec and Sat 2 Jan). Tom is Chloe's other parent.
class OtherParentsTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.find_or_create_by!(coach_profile: coach, payer: lisa, learner: chloe) { _1.joined_on = Date.new(2026, 9, 1) }
    ParentLinks.accept(ParentLinks.create(lisa, chloe, now: now), tom, now: now)
    travel_to now
  end

  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def chloe = learners(:chloe)
  def tom = @tom ||= User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [])
  def dec_19 = lessons(:chloe_dec_19)

  # The title and body of each notice one parent got from what the block does.
  def told(user = tom)
    before = Notification.where(user: user).pluck(:id)
    yield
    Notification.where(user: user).where.not(id: before).order(:created_at).map { [ _1.title, _1.body ] }
  end

  def asked(**more)
    create_confirmed(learner: :chloe, starts_at: t("2026-12-17 08:00"), ends_at: t("2026-12-17 09:00"), payer: lisa, status: "waiting_for_coach", **more)
  end

  def cancel_by_coach(scope: "this_lesson") = Lessons::CancelByCoach.new(coach, dec_19, reason: "other", scope: scope, note: "Sick", now: now).call

  test "a lesson that is accepted: Tom is told where and when, with no amount, and Lisa as before" do
    lesson = asked
    lisas = nil
    toms = told { lisas = told(lisa) { Requests::AcceptBooking.new(coach, lesson, now: now).call } }
    assert_equal [ [ "Chloe's lesson is booked", "Chloe has a lesson with Daniel on Thu 17 Dec, 8:00 am." ] ], toms
    assert_equal 1, lisas.size
    notice = Notification.where(user: tom).last
    assert_equal [ "/my/lessons/#{lesson.id}", "student" ], [ Push::Words.for(notice).address, notice.side ]
    assert_not Emails::Cancelled.about?(notice)
  end

  test "a weekly lesson is one notice, with the weeks that are skipped" do
    series = recurring_series(:sarah_koh_wednesdays)
    series.update_columns(learner_id: chloe.id, payer_id: lisa.id)
    toms = told { Requests::AcceptSeries.new(coach, series, now: now).call }
    assert_equal [ "Chloe's lessons are booked" ], toms.map(&:first)
    assert_match(/\AChloe has a weekly lesson with Daniel, Wednesdays at .+, from Wed \d+ Dec\./, toms.sole.last)
  end

  test "a lesson moved: the parent who neither pays nor answered is told, the others hear it as before" do
    request = Reschedules::Ask.new(lisa, dec_19, times: [ t("2026-12-13 09:00") ], now: now).call
    toms = told { Reschedules::Answer.new(request, by: users(:daniel), accept: true, now: now).call }
    assert_equal [ [ "Chloe's lesson moved", "Chloe's lesson with Daniel on Sat 19 Dec, 11:00 am moved to Sun 13 Dec, 9:00 am." ] ], toms
  end

  test "Tom asked to move it, or cancelled it himself: nothing twice" do
    request = Reschedules::Ask.new(tom, dec_19, times: [ t("2026-12-13 09:00") ], now: now).call
    assert_equal([ "Lesson moved" ], told { Reschedules::Answer.new(request, by: users(:daniel), accept: true, now: now).call }.map(&:first))
    assert_empty(told { Lessons::CancelByStudent.new(tom, dec_19.reload, scope: "this_lesson", now: now).call })
  end

  test "cancelled by Lisa or by Daniel, one lesson or the later ones too" do
    assert_equal([ [ "Chloe's lesson is cancelled", "Chloe's lesson with Daniel on Sat 19 Dec, 11:00 am is cancelled." ] ],
                 told { Lessons::CancelByStudent.new(lisa, dec_19, scope: "this_lesson", now: now).call })
    dec_19.cancellation.destroy!
    dec_19.update!(status: "confirmed")
    assert_equal([ [ "Chloe's lessons are cancelled", "Chloe's weekly lessons with Daniel are cancelled from Sat 19 Dec." ] ],
                 told { cancel_by_coach(scope: "all_later") })
  end

  test "a coach's holiday is one notice, and one more when it is taken away" do
    toms = told { Holidays::Set.new(coach, starts_on: Date.new(2027, 1, 2), ends_on: Date.new(2027, 1, 9), now: now).call }
    assert_equal [ [ "Chloe's lessons are cancelled", "Chloe's lessons with Daniel on Sat 2 Jan and Sat 9 Jan are cancelled." ] ], toms
    holiday = CoachHoliday.find_by!(coach_profile: coach, starts_on: Date.new(2027, 1, 2))
    toms = told { Holidays::Change.new(holiday, now: now).call }
    assert_equal [ [ "Chloe's lessons are on again", "Chloe's lessons with Daniel on Sat 2 Jan and Sat 9 Jan are on again." ] ], toms
  end

  test "a holiday Lisa sets for Chloe" do
    toms = told { StudentHolidays::Set.new(lisa, learners: [ chloe ], starts_on: Date.new(2026, 12, 19), ends_on: Date.new(2026, 12, 20), now: now).call }
    assert_equal [ [ "Chloe's lesson is cancelled", "Chloe's lesson with Daniel on Sat 19 Dec, 11:00 am is cancelled." ] ], toms
  end

  test "another place, once, and not when it stays the same" do
    edit = ->(place) { Lessons::EditDetails.new(coach, dec_19, ActionController::Parameters.new(location_name: place), now: now).call }
    Places.stub(:working?, false) do
      assert_equal([ [ "New place for Chloe's lesson", "Chloe's lesson with Daniel on Sat 19 Dec, 11:00 am is now at Kallang Tennis Centre." ] ],
                   told { edit.call("Kallang Tennis Centre") })
      assert_empty(told { edit.call("Kallang Tennis Centre") })
    end
  end

  test "a payment that fails cancels it: Tom reads that it is off, not why" do
    assert_equal([ [ "Chloe's lesson is cancelled", "Chloe's lesson with Daniel on Sat 19 Dec, 11:00 am is cancelled." ] ],
                 told { Payments::HoldFailed.new(dec_19, now: now).call })
  end

  test "a week the coach skips" do
    toms = told { Coach::SeriesWeekSkip.new(coach, recurring_series(:chloe_saturdays), dates: [ "2026-12-19" ], now: now).call }
    assert_equal [ [ "Chloe's lesson is cancelled", "Chloe's lesson with Daniel on Sat 19 Dec, 11:00 am is cancelled." ] ], toms
  end

  test "a parent who was removed hears nothing, nor does anyone about a student with a login of their own" do
    ParentLinks.remove(lisa, chloe, tom.id)
    assert_empty(told { cancel_by_coach })
    GuardianLink.create!(parent: tom, learner: lessons(:marcus_today).learner)
    lesson = create_confirmed(learner: :marcus, starts_at: t("2026-12-17 08:00"), ends_at: t("2026-12-17 09:00"))
    assert_empty(told { Lessons::CancelByCoach.new(coach, lesson, reason: "other", scope: "this_lesson", note: "Sick", now: now).call })
  end

  test "nothing is emailed" do
    assert_no_enqueued_emails do
      OtherParents.tell_of("cancelled", dec_19)
      assert_equal 1, Notification.where(user: tom, kind: "child_lesson_changed").count
    end
  end
end
