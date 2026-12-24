require "test_helper"

# "Add to calendar" on a lesson or a group class, for a coach whose lessons don't go into Google
# Calendar by themselves. Sat 12 Dec 2026, 8:45 am: Marcus's 9:00 am lesson with Daniel is confirmed.
class LessonCalendarFileTest < ActiveSupport::TestCase
  BACKSLASH = 92.chr

  def now = t("2026-12-12 08:45")
  def marcus = lessons(:marcus_today)

  # Daniel's class on Wed 16 Dec, 8:00 to 9:30 am, that Marcus has joined.
  def clinic
    @clinic ||= begin
      CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
      params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 90, location_name: "Kallang Tennis Centre",
                 capacity: 4, min_students: 1, title: "Beginners' clinic",
                 rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 } } }
      GroupClasses::Create.new(coach_profiles(:daniel), ActionController::Parameters.new(params), now: now).call.tap do |made|
        GroupClasses::Join.new(made, users(:marcus), now: now, myself: true).call
      end
    end
  end

  test "offered for a confirmed lesson that hasn't ended, while HiCoach doesn't keep the coach's Google Calendar" do
    assert LessonCalendarFile.offered?(marcus, now: now)
    assert_not LessonCalendarFile.offered?(marcus, now: t("2026-12-12 10:00"))
    marcus.update!(status: "cancelled")
    assert_not LessonCalendarFile.offered?(marcus, now: now)
  end

  test "not offered once a connected Google Calendar gets the lessons; offered again when Google stops HiCoach's access" do
    connection = calendar_connections(:daniel)
    connection.update!(access_token: "acc", refresh_token: "ref", token_expires_at: t("2027-12-31 00:00"))
    with_google_calendar do
      assert_not LessonCalendarFile.offered?(marcus, now: now)
      connection.update!(access_lost_at: now, refresh_token: nil)
      assert LessonCalendarFile.offered?(marcus, now: now)
    end
    # With Google Calendar off on this server, nothing is kept up to date.
    connection.update!(access_lost_at: nil, refresh_token: "ref")
    assert LessonCalendarFile.offered?(marcus, now: now)
  end

  test "the link names nothing, works for an hour, and a changed one finds nothing" do
    url = travel_to(now) { LessonCalendarFile.url(marcus) }
    assert url.start_with?("#{WebAddress.url('calendar/lesson')}?t=")
    assert_not_includes url, marcus.id
    token = Rack::Utils.parse_query(URI(url).query)["t"]
    travel_to(now + 59.minutes) { assert_equal marcus, LessonCalendarFile.find("lesson", token) }
    travel_to(now + 61.minutes) { assert_nil LessonCalendarFile.find("lesson", token) }
    assert_nil LessonCalendarFile.find("lesson", "#{token}x")
    assert_nil LessonCalendarFile.find("lesson", nil)
  end

  test "the file is the lesson as the HiCoach calendar shows it, in UTC, with CRLF line ends" do
    text = LessonCalendarFile.text(marcus, now: now)
    lines = text.split("\r\n")
    assert text.end_with?("\r\n")
    assert_equal %w[BEGIN:VCALENDAR VERSION:2.0], lines.first(2)
    assert_includes lines, "UID:lesson-#{marcus.id}@hicoach.app"
    assert_includes lines, "DTSTART:20261212T010000Z"
    assert_includes lines, "DTEND:20261212T020000Z"
    assert_includes lines, "SUMMARY:[HiCoach] Tennis Lesson with Marcus"
    assert_includes lines, "LOCATION:Farrer Park Tennis Centre"
    unfolded = text.gsub("\r\n ", "")
    assert_includes unfolded, "DESCRIPTION:Booked with HiCoach. To move or cancel this lesson#{BACKSLASH}, open it in HiCoach: " \
                              "https://coach.hicoach.app/#/lessons/#{marcus.id}#{BACKSLASH}n#{BACKSLASH}nDeleting it here"
    assert lines.all? { _1.bytesize <= 75 }, "a line is longer than 75 octets"
  end

  test "a group class: offered while it is open, at a link of its own, and the file names who is in it" do
    assert LessonCalendarFile.offered?(clinic, now: now)
    assert_not LessonCalendarFile.offered?(clinic, now: t("2026-12-16 09:30"))

    url = travel_to(now) { LessonCalendarFile.url(clinic) }
    assert url.start_with?("#{WebAddress.url('calendar/class')}?t=")
    token = Rack::Utils.parse_query(URI(url).query)["t"]
    travel_to(now) do
      assert_equal clinic, LessonCalendarFile.find("class", token)
      assert_nil LessonCalendarFile.find("lesson", token), "a class link opened a lesson"
    end

    text = LessonCalendarFile.text(clinic, now: now).gsub("\r\n ", "")
    lines = text.split("\r\n")
    assert_includes lines, "UID:class-#{clinic.id}@hicoach.app"
    assert_includes lines, "DTSTART:20261216T000000Z"
    assert_includes lines, "DTEND:20261216T013000Z"
    assert_includes lines, "SUMMARY:[HiCoach] Beginners' clinic with Marcus"
    assert_includes text, "https://coach.hicoach.app/#/classes/#{clinic.id}"
    assert_includes text, "Students: Marcus Tan"

    clinic.update!(status: "cancelled")
    assert_not LessonCalendarFile.offered?(clinic, now: now)
    travel_to(now) { assert_nil LessonCalendarFile.find("class", token) }
  end

  test "commas, semicolons and backslashes are escaped; a long line folds without splitting a character" do
    assert_equal "a#{BACKSLASH},b#{BACKSLASH};c#{BACKSLASH}#{BACKSLASH}d#{BACKSLASH}ne",
                 LessonCalendarFile.escape("a,b;c#{BACKSLASH}d\ne")
    assert_equal "a#{BACKSLASH}nb#{BACKSLASH}nc", LessonCalendarFile.escape("a\rb\r\nc"), "nothing typed ends its line"
    folded = LessonCalendarFile.fold("SUMMARY:#{'é' * 60}")
    assert(folded.split("\r\n").all? { _1.bytesize <= 75 })
    assert_equal "SUMMARY:#{'é' * 60}", folded.gsub("\r\n ", "")
  end
end
