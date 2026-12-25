require "test_helper"

# Daniel records that Chloe didn't show up for today's lesson, 11:00 am to 12:00 pm (Joshua, 21 Dec 2026).
# It is a record only: the charge, the credit and Daniel's pay stay as they are, and nobody is told.
class StudentNoShowsTest < ActiveSupport::TestCase
  def lesson = lessons(:chloe_today)
  def record(at: "2026-12-12 11:20", on: lesson) = StudentNoShows.record(on, now: t(at))
  def undo(at: "2026-12-12 11:30", on: lesson) = StudentNoShows.undo(on, now: t(at))
  def refusal(&) = assert_raises(Requests::Refused, &).code
  def recorded?(of = lesson) = StudentNoShows.recorded?(of.reload)
  def open?(at: "2026-12-12 11:20", of: lesson) = StudentNoShows.open?(of.reload, now: t(at))

  def weather(played, on: lesson)
    WeatherReport.create!(lesson: on, reported_by: users(:daniel), stopped_at: on.starts_at + played.minutes, step_minutes: 15,
                          played_minutes: played, unplayed_minutes: 60 - played, reported_at: on.starts_at + played.minutes)
  end

  test "it can be recorded from the lesson's start until 48 hours after its end" do
    times = [ "2026-12-12 10:59", "2026-12-12 11:00", "2026-12-14 11:59", "2026-12-14 12:00" ]
    assert_equal([ false, true, true, false ], times.map { open?(at: _1) })
    assert_equal("cant_record_no_show", refusal { record(at: times.first) })
    assert_equal("cant_record_no_show", refusal { record(at: times.last) })
    assert_nil lesson.reload.student_no_show_at
    record(at: times[2])
    assert_equal t("2026-12-14 11:59"), lesson.reload.student_no_show_at
  end

  test "sent again it keeps the first time, and undoing what isn't there changes nothing" do
    undo
    record
    record(at: "2026-12-12 11:40")
    record(at: "2026-12-15 09:00")
    assert_equal t("2026-12-12 11:20"), lesson.reload.student_no_show_at
  end

  test "it can be undone until 48 hours after the end, and recorded again" do
    record
    undo
    assert_not recorded?
    record(at: "2026-12-12 11:45")
    assert_equal t("2026-12-12 11:45"), lesson.reload.student_no_show_at
    assert_equal("cant_undo_no_show", refusal { undo(at: "2026-12-14 12:00") })
    assert recorded?
  end

  test "only for a lesson that went ahead as booked" do
    (Lesson::STATUSES - %w[confirmed completed]).each do |status|
      lesson.update_columns(status: status)
      assert_not open?, status
      assert_equal("cant_record_no_show", refusal { record }, status)
    end
    lesson.update_columns(status: "completed")
    assert open?
  end

  test "not while a report that Daniel didn't show up waits, nor once it stands; it can after he said he was there, or it was taken back" do
    report = NoShows::Report.new(users(:lisa), lesson, now: t("2026-12-12 11:12")).call
    assert_equal("cant_record_no_show", refusal { record })
    { "accepted" => false, "declined" => true, "withdrawn" => true }.each do |status, possible|
      report.update!(status: status)
      assert_equal possible, open?, status
    end
  end

  test "not once HiCoach gave money back for a report Daniel denied, that he didn't show up or that it rained: Chloe was there" do
    denied = [ NoShowReport.new(lesson: lesson, reported_by: users(:lisa), status: "declined", reported_at: t("2026-12-12 11:12")),
               StudentWeatherReport.new(lesson: lesson, reported_by: users(:lisa), status: "declined", reported_at: t("2026-12-12 11:12"), stopped_at: t("2026-12-12 11:30")) ]
    record
    disagreement = Disagreement.create!(lesson: lesson, side: "student", opened_by: users(:lisa), opened_at: t("2026-12-12 12:30"), reason: "We waited.")
    denied.each do |report|
      report.save!
      { nil => true, "unchanged" => true, "refunded" => false }.each do |outcome, stands|
        disagreement.update_columns(outcome: outcome)
        assert_equal [ stands, stands ], [ recorded?, StudentNoShows.recorded.exists?(lesson.id) ], [ report.class, outcome ].inspect
        lesson.update_columns(student_no_show_at: nil)
        assert_equal stands, open?, [ report.class, outcome ].inspect
        lesson.update_columns(student_no_show_at: t("2026-12-12 11:20"))
      end
      report.destroy!
    end
    assert recorded?, "money back for something else says nothing about who was there"
  end

  # Such a report is about a place, so it names no lesson (ForLessonOrClass).
  test "a report that a coach missed a group class leaves every coach's lessons as they are" do
    record
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
    give_card(users(:marcus))
    travel_to t("2026-12-11 08:00") do
      clinic = { title: "Clinic", starts_at: "2026-12-12T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang", capacity: 4, min_students: 1,
                 rates: (1..4).map { { students: _1, hourly_rate_cents: 5000 } } }
      @class = GroupClasses::Create.new(coach_profiles(:daniel), ActionController::Parameters.new(clinic), now: Time.current).call
      GroupClasses::Join.new(@class, users(:marcus), now: Time.current, myself: true).call
    end
    report = travel_to(t("2026-12-12 08:12")) { NoShows::Report.new(users(:marcus), @class.places.sole, now: Time.current).call }
    %w[waiting accepted].each do |status|
      report.update!(status: status)
      assert recorded?, status
      assert_equal [ lesson ], StudentNoShows.recorded.to_a, status
    end
    undo
    assert open?
  end

  test "not for a lesson weather stopped, however much was played, nor while the student's weather report waits" do
    waiting = StudentWeatherReport.create!(lesson: lesson, reported_by: users(:lisa), reported_at: t("2026-12-12 11:10"),
                                           stopped_at: t("2026-12-12 11:10"), status: "waiting")
    assert_equal("cant_record_no_show", refusal { record })
    waiting.update!(status: "declined")
    assert open?
    [ 0, 45 ].each do |played|
      report = weather(played)
      assert_not open?, "#{played} min played"
      report.destroy!
      lesson.reload
    end
  end

  test "Lisa can still report Daniel after he recorded it, and his record doesn't stand until he says he was there" do
    record
    report = NoShows::Report.new(users(:lisa), lesson, now: t("2026-12-12 11:25")).call
    assert_not recorded?
    assert_empty StudentNoShows.recorded
    NoShows::Answer.new(lesson, agree: false, now: t("2026-12-12 11:30"), by: users(:daniel)).call
    assert_equal "declined", report.reload.status
    assert recorded?
    assert_equal [ lesson ], StudentNoShows.recorded.to_a
  end

  test "a record on a lesson that weather then stopped, or that was cancelled, isn't counted" do
    record
    report = weather(30)
    assert_not recorded?
    report.destroy!
    assert recorded?
    lesson.update_columns(status: "cancelled")
    assert_not recorded?
    assert_empty StudentNoShows.recorded
  end

  test "nobody is told, and the lesson's status, credit and history stay as they were" do
    before = lesson.reload.attributes.except("student_no_show_at", "updated_at")
    assert_no_difference -> { [ Notification.count, LessonEvent.count, CreditUse.count, CreditBatch.count, Cancellation.count, CoachEarning.count ].sum } do
      record
      assert_equal before, lesson.reload.attributes.except("student_no_show_at", "updated_at")
      undo
    end
  end

  # Two card lessons of the same length, held and charged by the same jobs; Marcus missed the second.
  test "the card is charged the same and Daniel earns the same, recorded or not" do
    with_payments do
      came, missed = travel_to(t("2026-12-10 09:00")) do
        give_card(users(:marcus))
        [ 14, 16 ].map { |hour| create_confirmed(learner: :marcus, starts_at: t("2026-12-12 #{hour}:00"), ends_at: t("2026-12-12 #{hour + 1}:00")) }
      end
      travel_to(t("2026-12-10 09:02")) { CardHoldsJob.perform_now }
      record(at: "2026-12-12 16:20", on: missed)
      travel_to(t("2026-12-12 17:01")) { CardChargesJob.perform_now }
      results = [ came, missed ].map do |lesson|
        [ lesson.reload.status, lesson.card_payments.map { [ _1.status, _1.charged_cents ] }, CoachEarning.where(lesson: lesson).pluck(:amount_cents) ]
      end
      assert_equal [ "completed", [ [ "charged", 8000 ] ], [ 7612 ] ], results.first
      assert_equal results.first, results.last
      assert recorded?(missed)
    end
  end
end
