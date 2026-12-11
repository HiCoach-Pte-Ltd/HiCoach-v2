require "test_helper"

# Telling the coach it rained near a lesson's place in the last hour (spec, "Rain notice"). Marcus's
# lesson is on Sat 12 Dec, 9:00 am to 10:00 am, at Farrer Park Tennis Centre.
class RainNoticesTest < ActiveSupport::TestCase
  setup do
    @place = Place.create!(google_place_id: "ChIJfarrer02", latitude: 1.312901, longitude: 103.850116,
                           position_fetched_at: t("2026-12-10 09:00"))
    lessons(:marcus_today).update_columns(place_id: @place.id)
    @daniel = coach_profiles(:daniel)
  end

  # readings: time on 12 Dec => mm at the one station, about 120 m from the court.
  def rain(readings)
    feed = WeatherFeed.find_or_initialize_by(name: "nea_rain")
    feed.update!(fetched_at: t("2026-12-12 08:45"), payload: {
      "stations" => { "S1" => [ 1.3135, 103.851 ] },
      "readings" => readings.map { |at, mm| { "at" => t("2026-12-12 #{at}").iso8601, "mm" => { "S1" => mm } } }
    })
  end

  def record(at) = travel_to(t("2026-12-12 #{at}")) { Rain::Notices.record(now: Time.current) }
  def told = Notification.where(user: @daniel.user, kind: "rain_before_lesson")
  def open(at, coach = @daniel) = travel_to(t("2026-12-12 #{at}")) { Rain::Notices.open_for(coach, now: Time.current) }

  def group_class
    @group_class ||= GroupClass.create!(coach_profile: @daniel, sport: sports(:tennis), starts_at: t("2026-12-12 09:15"),
                                        ends_at: t("2026-12-12 10:30"), location_name: "Farrer Park Tennis Centre", place: @place,
                                        title: "Saturday beginners", capacity: 4, min_students: 2,
                                        rates: { "2" => 6000, "3" => 5000, "4" => 5500 })
  end

  test "the coach is told once for a lesson, however often it rains" do
    rain("08:10" => 0.2)
    record("08:13")
    rain("08:10" => 0.2, "08:15" => 4.8)
    record("08:18")
    assert_equal lessons(:marcus_today), told.sole.lesson
  end

  test "nothing is said when it is dry, before the hour, once the lesson has started, or when it is off" do
    rain("08:10" => 0)
    record("08:13")
    rain("07:50" => 2.0, "08:50" => 2.0)
    record("07:55")
    record("09:00")
    lessons(:marcus_today).update_columns(status: "cancelled")
    record("08:53")
    assert_empty told
  end

  test "a lesson moved to another time after a notice gets one of its own" do
    rain("08:10" => 1.0)
    record("08:13")
    lessons(:marcus_today).update_columns(starts_at: t("2026-12-12 09:10"), ends_at: t("2026-12-12 10:10"))
    record("08:13")
    assert_equal 2, told.count
  end

  test "a group class counts once a student is in it" do
    lessons(:marcus_today).update_columns(place_id: nil)
    group_class
    rain("08:30" => 1.0)
    record("08:33")
    assert_empty told, "nobody has joined"

    GroupClassPlace.create!(group_class: group_class, learner: learners(:marcus), payer: users(:marcus))
    2.times { record("08:33") }
    assert_equal group_class.id, told.sole.data["group_class_id"]
    assert_equal [ { id: told.sole.id, title: "Rain near Farrer Park Tennis Centre in the last hour",
                     line: "Before your 9:15 am class, Saturday beginners.", lesson_id: nil, group_class_id: group_class.id, ask: nil } ],
                 open("08:33")
  end

  test "an open notice says where it rained, before which lesson, and carries the question for the student" do
    rain("08:10" => 0.2)
    record("08:13")
    notice = open("08:14").sole
    assert_equal({ id: told.sole.id, title: "Rain near Farrer Park Tennis Centre in the last hour",
                   line: "Before your 9:00 am lesson with Marcus Tan.", lesson_id: lessons(:marcus_today).id, group_class_id: nil },
                 notice.except(:ask))
    assert_equal "Ask Marcus about the court", notice[:ask][:label]
    assert_empty open("08:14", coach_profiles(:other_coach))
  end

  test "a notice is over once read, once the lesson starts, is moved or is off, and once the rain is over an hour ago" do
    rain("08:10" => 0.2, "08:15" => 0, "08:50" => 0)
    record("08:18")
    assert_equal 1, open("08:53").size
    assert_empty open("09:00")
    rain("08:10" => 0, "08:50" => 0)
    assert_empty open("08:53")

    rain("08:10" => 0.2, "08:50" => 0)
    lesson = lessons(:marcus_today)
    lesson.update_columns(starts_at: t("2026-12-12 09:10"))
    assert_empty open("08:53"), "moved"
    lesson.update_columns(starts_at: t("2026-12-12 09:00"), status: "cancelled")
    assert_empty open("08:53"), "off"
    lesson.update_columns(status: "confirmed")
    assert_equal 1, open("08:53").size
    told.update_all(read_at: t("2026-12-12 08:20"))
    assert_empty open("08:53"), "read"
  end
end
