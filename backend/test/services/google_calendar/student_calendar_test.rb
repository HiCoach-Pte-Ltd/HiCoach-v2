require "test_helper"
require "minitest/mock"

# A student's or parent's own Google Calendar (Joshua, 10 Dec 2026): the lessons and classes they pay
# for go into a "HiCoach" calendar there, named for the coach, and one they delete stays deleted.
# Sat 12 Dec 2026, 8:45 am: Lisa pays for her daughter Chloe's Saturday lessons with Daniel ("Chloe's
# backhand").
class GoogleCalendarStudentCalendarTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  def now = t("2026-12-12 08:45")
  def lisa = users(:lisa)
  def connection = calendar_connections(:lisa)

  setup do
    [ connection, calendar_connections(:priya) ].each do
      _1.update!(access_token: "acc", refresh_token: "ref", token_expires_at: t("2027-12-31 00:00"))
    end
  end

  def write(at = now, conn = connection) = GoogleCalendar::WriteLessons.new(conn.reload, now: at).call
  def calendar(conn = connection) = conn.reload.hicoach_calendar_id
  def row_for(record) = connection.calendar_events.find_by!(record_id: record.id)
  def event_for(record) = @fake.made.fetch(calendar).fetch(row_for(record).google_event_id)

  # Whether the lesson's event is in Lisa's calendar (Chloe has other lessons with the same title).
  def shown?(record)
    row = connection.calendar_events.find_by(record_id: record.id)
    row.present? && row.written != GoogleCalendar::WriteLessons::DELETED && event_for(record).status != "cancelled"
  end

  def google
    with_google_calendar do |fake|
      @fake = fake
      yield fake
    end
  end

  def chloe_wednesday
    create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-16 16:00"), ends_at: t("2026-12-16 17:00"))
  end

  test "a parent's calendar: their child's lessons, named for the child and the coach, linked to the lesson's page" do
    google do |fake|
      lesson = chloe_wednesday
      write
      titles = fake.titles(calendar)
      assert_includes titles, "[HiCoach] Chloe's Tennis Lesson with Daniel"
      assert_includes titles, "[HiCoach] Chloe's backhand with Daniel"
      assert_not_includes titles, "[HiCoach] Tennis Lesson with Marcus"
      event = fake.made.fetch(calendar).fetch(row_for(lesson).google_event_id)
      assert_equal "Booked with HiCoach. To move or cancel this lesson, open it in HiCoach: " \
                   "https://hicoach.app/home/lessons/#{lesson.id}\n\nDeleting it here doesn't cancel the lesson.", event.description
    end
  end

  test "the student's own lesson has no name; a class with two children names both" do
    google do |fake|
      create_confirmed(learner: :priya, starts_at: t("2026-12-17 07:00"), ends_at: t("2026-12-17 08:00"))
      write(now, calendar_connections(:priya))
      assert_includes fake.titles(calendar(calendar_connections(:priya))), "[HiCoach] Tennis Lesson with Daniel"

      group_class = GroupClass.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), starts_at: t("2026-12-18 18:00"),
                                       ends_at: t("2026-12-18 19:30"), location_name: "Kallang Tennis Centre", capacity: 6,
                                       min_students: 2, rates: (2..6).to_h { [ _1.to_s, 5000 ] })
      ethan = Learner.create!(name: "Ethan Moh", birth_year: 2019)
      [ learners(:chloe), ethan ].each { GroupClassPlace.create!(group_class: group_class, learner: _1, payer: lisa) }
      write
      assert_includes fake.titles(calendar), "[HiCoach] Chloe and Ethan's Tennis Group Class with Daniel"
      assert_includes fake.made.fetch(calendar).fetch(row_for(group_class).google_event_id).description, group_class.url
    end
  end

  test "nobody else's lesson or class goes into it, not even their own coach's others" do
    google do |fake|
      theirs = create_confirmed(learner: :marcus, starts_at: t("2026-12-17 07:00"), ends_at: t("2026-12-17 08:00"))
      group_class = GroupClass.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), starts_at: t("2026-12-18 18:00"),
                                       ends_at: t("2026-12-18 19:30"), location_name: "Kallang Tennis Centre", capacity: 6,
                                       min_students: 1, rates: (1..6).to_h { [ _1.to_s, 5000 ] })
      GroupClassPlace.create!(group_class: group_class, learner: learners(:marcus), payer: users(:marcus))
      write
      assert_not_empty fake.titles(calendar)
      assert_not connection.calendar_events.exists?(record_id: [ theirs.id, group_class.id ])
      assert_empty fake.titles(calendar).grep_v(/Chloe/)
    end
  end

  test "a lesson still waiting for an answer isn't in it; once Daniel accepts it, it is" do
    google do
      request = create_request(learner: :chloe, payer: lisa, starts_at: t("2026-12-17 10:00"), ends_at: t("2026-12-17 11:00"))
      sent = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-17 14:00"), ends_at: t("2026-12-17 15:00"),
                              status: "waiting_for_student")
      write
      assert_equal [ true, false, false ], [ lessons(:chloe_today), request, sent ].map { shown?(_1) }

      Requests::AcceptBooking.new(coach_profiles(:daniel), request, now: now).call
      write
      assert_equal [ true, false ], [ request, sent ].map { shown?(_1) }
    end
  end

  test "an event the student deletes stays deleted, even when the lesson moves, and nobody is told" do
    google do |fake|
      lesson = chloe_wednesday
      write
      fake.coach_deletes(calendar, row_for(lesson).google_event_id)
      write
      assert_not shown?(lesson)

      lesson.update!(starts_at: t("2026-12-16 17:00"), ends_at: t("2026-12-16 18:00"))
      write
      assert_not shown?(lesson)
      assert_equal t("2026-12-16 16:00"), event_for(lesson).starts_at
      assert_empty Notification.where(user: lisa, kind: "calendar_event_restored")
    end
  end

  test "a moved lesson moves its event; a cancelled one leaves the student's calendar" do
    google do |fake|
      lesson = chloe_wednesday
      write
      lesson.update!(starts_at: t("2026-12-16 17:00"), ends_at: t("2026-12-16 18:00"))
      write
      assert_equal t("2026-12-16 17:00"), fake.made.fetch(calendar).fetch(row_for(lesson).google_event_id).starts_at

      event_id = row_for(lesson).google_event_id
      lesson.update!(status: "cancelled")
      write
      assert_not shown?(lesson)
      assert_not fake.made.fetch(calendar).key?(event_id)
    end
  end

  test "an event the student makes repeat is left, every day of it, until the lesson changes" do
    google do |fake|
      write
      lesson = lessons(:chloe_today)
      event_id = row_for(lesson).google_event_id
      fake.coach_repeats(calendar, event_id)
      fake.writes.clear
      2.times { write }
      assert_empty fake.writes

      lesson.update!(title: "Volleys")
      write
      assert_not fake.made.fetch(calendar).key?(event_id)
      event = fake.made.fetch(calendar).fetch(row_for(lesson).google_event_id)
      assert_equal [ false, "[HiCoach] Chloe's Volleys with Daniel" ], [ event.repeats, event.summary ]
    end
  end

  test "saving a lesson brings the paying student's calendar up to date too" do
    google do
      assert_enqueued_with(job: CalendarEventsJob, args: [ connection.id ]) { lessons(:chloe_today).update!(title: "Volleys") }
    end
  end

  test "Google ending HiCoach's access is told once, also when two readings find out together" do
    google do |fake|
      connection.update!(token_expires_at: now)
      fake.lost = true
      copies = Array.new(2) { CalendarConnection.find(connection.id) }
      copies.each { |copy| assert_raises(GoogleCalendar::AccessLost) { GoogleCalendar::Access.new(copy, now: now).token } }

      notice = Notification.where(user: lisa, kind: "calendar_access_lost").sole
      assert_equal [ "student", "Google Calendar is disconnected",
                     "Google stopped HiCoach's access. \"Busy for you\" no longer shows when you book, and new lessons don't go into it. " \
                     "Connect it again to fix this.", "/my/account/calendar" ],
                   [ notice.side, notice.title, notice.body, Push::Words.for(notice).address ]
      assert_empty ActionMailer::Base.deliveries
    end
  end

  test "access ended while the token held still has time on it is told by the next reading, not when the token runs out" do
    google do |fake|
      connection.update!(access_token: "held", token_expires_at: now + 50.minutes, blocking_ids: [ "mine" ],
                         calendars: [ { "id" => "mine", "name" => "Mine", "main" => true } ])
      fake.lost = true
      assert_raises(GoogleCalendar::AccessLost) { GoogleCalendar::BusyTimes.new(connection, now: now).call }
      assert connection.reload.access_lost?
      assert_equal 1, Notification.where(user: lisa, kind: "calendar_access_lost").count
    end
  end

  test "writing lessons finds it too; a token Google refuses while it still gives another is only replaced" do
    google do |fake|
      connection.update!(access_token: "held", token_expires_at: now + 50.minutes)
      refused = ->(token, *, **) { raise GoogleCalendar::AccessLost, "401" if token == "held" }
      fake.stub(:events, refused) { fake.stub(:create_calendar, refused) { assert_raises(GoogleCalendar::Unavailable) { write } } }
      assert_not connection.reload.access_lost?
      assert_not_equal "held", connection.access_token

      fake.lost = true
      assert_raises(GoogleCalendar::AccessLost) { write }
      assert connection.reload.access_lost?
    end
  end

  test "a reading that began before the person connected again doesn't take the new access away" do
    google do |fake|
      connection.update!(token_expires_at: now)
      old = CalendarConnection.find(connection.id)
      connection.update!(refresh_token: "new", token_expires_at: now + 1.hour)
      fake.lost = true
      assert_raises(GoogleCalendar::AccessLost) { GoogleCalendar::Access.new(old, now: now).token }
      assert_not connection.reload.access_lost?
      assert_empty Notification.where(kind: "calendar_access_lost")
    end
  end
end
