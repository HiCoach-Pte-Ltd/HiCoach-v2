require "test_helper"

# The lines that name calendars, with each mix of Google Calendar, Apple Calendar on an iPhone and none
# (spec, slice 9's choice 12): "Google Calendar" when every calendar named is Google's, "calendar" when
# one is an iPhone's. Sat 12 Dec 2026, 8:45 am. Daniel coaches; Priya's Sun 13 Dec lesson is held on her
# card; Chloe's Saturdays are paid by Lisa. Daniel, Priya, Lisa, Sarah and Ravi start with the sample
# Google connections.
class CalendarWordsTest < ActiveSupport::TestCase
  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)

  def on_iphone(name)
    user = users(name)
    user.calendar_connections.delete_all
    sign_in = AllowlistedJwt.create!(user: user, jti: SecureRandom.uuid, exp: now + 30.days)
    CalendarConnection.create!(user: user, provider: "iphone", phone_id: "iphone-#{name}-made-up", allowlisted_jwt: sign_in)
  end

  def no_calendar(name) = users(name).calendar_connections.delete_all

  def calendar_line(fixture = :priya_next_sunday, scope: "this_lesson")
    Coach::CancellationPreview.new(coach, lessons(fixture), reason: "other", scope: scope, now: now).call[:outcome].last
  end

  test "one lesson cancelled: both on Google names Google Calendar, and an iPhone on either side says calendar" do
    assert_equal "The lesson leaves your Google Calendar and Priya's.", calendar_line
    on_iphone(:daniel)
    assert_equal "The lesson leaves your calendar and Priya's.", calendar_line
    on_iphone(:priya)
    assert_equal "The lesson leaves your calendar and Priya's.", calendar_line
  end

  test "one lesson cancelled: coach on Google, student on an iPhone" do
    on_iphone(:priya)
    assert_equal "The lesson leaves your calendar and Priya's.", calendar_line
  end

  test "one lesson cancelled: only one side has a calendar, or nobody" do
    no_calendar(:priya)
    assert_equal "The lesson leaves your Google Calendar.", calendar_line
    on_iphone(:daniel)
    assert_equal "The lesson leaves your calendar.", calendar_line

    no_calendar(:daniel)
    CalendarConnection.create!(user: users(:priya), provider: "google", google_account: "priya.lim@gmail.example")
    assert_equal "The lesson leaves Priya's Google Calendar.", calendar_line
    on_iphone(:priya)
    assert_equal "The lesson leaves Priya's calendar.", calendar_line

    no_calendar(:priya)
    assert_equal [ "Priya isn't charged. The S$80 hold on the card is released.",
                   "You get 1 penalty point, because the lesson is less than 24 hours away." ],
                 Coach::CancellationPreview.new(coach, lessons(:priya_next_sunday), reason: "other", scope: "this_lesson", now: now).call[:outcome]
  end

  test "a series cancelled from a lesson on: the lessons leave the calendars" do
    assert_equal "The lessons leave your Google Calendar and Lisa's.", calendar_line(:chloe_dec_19, scope: "all_later")
    on_iphone(:daniel)
    assert_equal "The lessons leave your calendar and Lisa's.", calendar_line(:chloe_dec_19, scope: "all_later")
    no_calendar(:daniel)
    assert_equal "The lessons leave Lisa's Google Calendar.", calendar_line(:chloe_dec_19, scope: "all_later")
    on_iphone(:lisa)
    assert_equal "The lessons leave Lisa's calendar.", calendar_line(:chloe_dec_19, scope: "all_later")
  end

  test "a holiday: the lessons leave the coach's calendar and the students'" do
    what = -> { Coach::HolidayPreview.new(coach, starts_on: Date.new(2026, 12, 14), ends_on: Date.new(2026, 12, 16), now: t("2026-12-13 20:00")).call[:what_happens].first }
    assert_equal "The lessons leave your Google Calendar and your students'.", what.call
    on_iphone(:daniel)
    assert_equal "The lessons leave your calendar and your students'.", what.call
    no_calendar(:daniel)
    assert_equal "The lessons leave your students' Google Calendars.", what.call
    on_iphone(:ravi_nair)
    assert_equal "The lessons leave your students' calendars.", what.call
  end

  test "Add to calendar is left out for a coach with Apple Calendar on, also while Google Calendar is off here" do
    lesson = lessons(:marcus_today)
    assert LessonCalendarFile.offered?(lesson, now: now)
    connection = on_iphone(:daniel)
    assert_not LessonCalendarFile.offered?(lesson, now: now)
    with_google_calendar { assert_not LessonCalendarFile.offered?(lesson, now: now) }
    connection.destroy!
    assert LessonCalendarFile.offered?(lesson, now: now)
  end

  test "all_google? reads everyone's providers in one query, never the tokens; a Google Calendar that lost its access is still Google's" do
    people = [ users(:daniel), users(:priya), users(:lisa), nil, users(:marcus) ]
    sql = []
    counting = ->(*, payload) { sql << payload[:sql] unless payload[:name] == "SCHEMA" }
    ActiveSupport::Notifications.subscribed(counting, "sql.active_record") { assert CalendarConnection.all_google?(people) }
    assert_equal 1, sql.size
    assert_no_match(/\*|token/, sql.first)

    calendar_connections(:priya).update!(access_lost_at: now)
    assert CalendarConnection.all_google?(people)
    on_iphone(:lisa)
    assert_not CalendarConnection.all_google?(people)
    assert CalendarConnection.all_google?([ users(:marcus) ]), "nobody's calendar named: nothing says otherwise"
  end

  test "the calendar labels" do
    google = calendar_connections(:daniel)
    assert_equal [ "Google Calendar connected", "Apple Calendar connected", nil ], [ google, on_iphone(:lisa), nil ].map { Copy.calendar_label(_1) }
    google.update!(access_lost_at: now)
    assert_nil Copy.calendar_label(google)
  end

  test "an iPhone that has sent nothing for a day: Schedule says when it last did, and Google's label never changes" do
    google = calendar_connections(:daniel)
    google.update!(busy_read_at: now - 5.days)
    assert_equal "Google Calendar connected", Coach::Schedule.new(coach, now: now).call[:calendar_label]

    on_iphone(:daniel).update!(busy_read_at: now)
    said = [ 23.hours, 25.hours, 5.days ].map { Coach::Schedule.new(CoachProfile.find(coach.id), now: now + _1).call[:calendar_label] }
    assert_equal [ "Apple Calendar connected", "Apple Calendar: last sent Sat 12 Dec", "Apple Calendar: last sent Sat 12 Dec" ], said
  end
end
