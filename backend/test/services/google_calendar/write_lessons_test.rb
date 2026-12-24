require "test_helper"
require "minitest/mock"

# Lessons and group classes in the coach's "HiCoach" calendar at Google (spec, "Google Calendar
# sync", 9 Dec 2026). Daniel's fixture lessons to come: Marcus at 9:00 today, Chloe's backhand at
# 11:00 (a series), Priya and Alex tomorrow.
class GoogleCalendarWriteLessonsTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  def daniel = users(:daniel)
  def now = t("2026-12-12 08:45")
  def connection = calendar_connections(:daniel)

  setup do
    connection.update!(access_token: "acc", refresh_token: "ref", token_expires_at: t("2027-12-31 00:00"))
  end

  def write(at = now) = GoogleCalendar::WriteLessons.new(connection.reload, now: at).call
  def calendar = connection.reload.hicoach_calendar_id
  def event_for(record) = @google.made.fetch(calendar).fetch(connection.calendar_events.find_by!(record_id: record.id).google_event_id)
  def notices = Notification.where(user: daniel, kind: "calendar_event_restored")

  def make_class(starts_at, joined: [], **attributes)
    group_class = GroupClass.create!({ coach_profile: coach_profiles(:daniel), sport: sports(:tennis), starts_at: t(starts_at),
                                       ends_at: t(starts_at) + 90.minutes, location_name: "Kallang Tennis Centre",
                                       capacity: 6, min_students: 2, rates: (2..6).to_h { [ _1.to_s, 5000 ] } }.merge(attributes))
    joined.each { GroupClassPlace.create!(group_class: group_class, learner: learners(_1), payer: users(:lisa)) }
    group_class
  end

  def google
    with_google_calendar do |fake|
      @google = fake
      yield fake
    end
  end

  test "the first time, HiCoach makes its calendar, shows it, and writes every lesson and class to come" do
    google do |fake|
      group_class = make_class("2026-12-14 18:00", joined: %i[chloe alex priya marcus])
      write

      assert_equal [ calendar ], fake.shown
      titles = fake.titles(calendar)
      assert_includes titles, "[HiCoach] Tennis Lesson with Marcus"
      assert_includes titles, "[HiCoach] Chloe's backhand with Chloe"
      assert_includes titles, "[HiCoach] Tennis Group Class with Chloe, Alex, Priya and 1 more"
      assert_equal GoogleCalendar::Events.new(coach_profiles(:daniel), from: now, to: now + 12.weeks).call.size, titles.size

      marcus = event_for(lessons(:marcus_today))
      assert_equal [ "Farrer Park Tennis Centre", t("2026-12-12 09:00"), t("2026-12-12 10:00") ], [ marcus.location, marcus.starts_at, marcus.ends_at ]
      assert_equal "Booked with HiCoach. To move or cancel this lesson, open it in HiCoach: " \
                   "https://coach.hicoach.app/#/lessons/#{lessons(:marcus_today).id}\n\nDeleting it here doesn't cancel the lesson.",
                   marcus.description
      assert_includes event_for(group_class).description, "\n\nStudents: Chloe, Alex Tan, Priya Lim, Marcus Tan"
      assert_includes event_for(group_class).description, "#/classes/#{group_class.id}"
      assert_empty notices

      # Nothing changed: nothing is written again.
      fake.writes.clear
      write
      assert_empty fake.writes
    end
  end

  test "the place has its address after its name, unless the address names it already" do
    google do
      place = Place.create!(google_place_id: "ChIJfarrer", address: "1 Farrer Park Rd, Singapore")
      lessons(:marcus_today).update!(place: place)
      write
      assert_equal "Farrer Park Tennis Centre, 1 Farrer Park Rd, Singapore", event_for(lessons(:marcus_today)).location
      place.update!(address: "Farrer Park Tennis Centre, 1 Farrer Park Rd, Singapore")
      write
      assert_equal "Farrer Park Tennis Centre", event_for(lessons(:marcus_today)).location
    end
  end

  test "class titles: its own title, fewer names, and none before anyone joins" do
    google do |fake|
      make_class("2026-12-14 18:00", joined: %i[chloe alex], title: "Beginners' clinic")
      make_class("2026-12-15 18:00")
      write
      assert_includes fake.titles(calendar), "[HiCoach] Beginners' clinic with Chloe and Alex"
      assert_includes fake.titles(calendar), "[HiCoach] Tennis Group Class"
    end
  end

  test "a lesson moved in HiCoach moves its event; a cancelled one loses its event; nobody is told" do
    google do |fake|
      write
      priya = lessons(:priya_next_sunday)
      priya.update!(starts_at: t("2026-12-13 15:00"), ends_at: t("2026-12-13 16:00"))
      write
      assert_equal t("2026-12-13 15:00"), event_for(priya).starts_at

      lessons(:alex_next_sunday).update!(status: "cancelled")
      write
      assert_not_includes fake.titles(calendar), "[HiCoach] Tennis Lesson with Alex"
      assert_nil connection.calendar_events.find_by(record_id: lessons(:alex_next_sunday).id)
      assert_empty notices
    end
  end

  test "a lesson still waiting for an answer isn't in the calendar; once Daniel accepts it, it is" do
    google do |fake|
      request = create_request(learner: :sarah_koh, starts_at: t("2026-12-17 10:00"), ends_at: t("2026-12-17 11:00"), title: "First try")
      create_confirmed(learner: :nina, starts_at: t("2026-12-17 14:00"), ends_at: t("2026-12-17 15:00"), title: "Second try",
                       status: "waiting_for_student")
      write
      assert_empty fake.titles(calendar).grep(/ try /)

      Requests::AcceptBooking.new(coach_profiles(:daniel), request, now: now).call
      write
      assert_equal [ "[HiCoach] First try with Sarah" ], fake.titles(calendar).grep(/ try /)
      assert_equal t("2026-12-17 10:00"), event_for(request).starts_at
    end
  end

  test "a student joining a class changes its title" do
    google do |fake|
      group_class = make_class("2026-12-14 18:00", joined: %i[chloe])
      write
      GroupClassPlace.create!(group_class: group_class, learner: learners(:alex), payer: users(:alex))
      write
      assert_equal "[HiCoach] Tennis Group Class with Chloe and Alex", event_for(group_class).summary
      assert_empty notices
    end
  end

  test "an event the coach deletes in Google Calendar is put back, and the coach is told" do
    google do |fake|
      write
      row = connection.calendar_events.find_by!(record_id: lessons(:marcus_today).id)
      fake.coach_deletes(calendar, row.google_event_id)
      write

      assert_includes fake.titles(calendar), "[HiCoach] Tennis Lesson with Marcus"
      notice = notices.sole
      assert_equal lessons(:marcus_today), notice.lesson
      assert_equal "Lessons can only be cancelled in HiCoach. We've put Tennis Lesson with Marcus back in your calendar.",
                   notice.data["line"]
      assert_equal true, notice.data["deleted"]
    end
  end

  test "an event the coach moves in Google Calendar is put back as it was, and the coach is told" do
    google do |fake|
      write
      row = connection.calendar_events.find_by!(record_id: lessons(:priya_next_sunday).id)
      fake.coach_moves(calendar, row.google_event_id, 2.hours)
      write

      assert_equal t("2026-12-13 08:00"), event_for(lessons(:priya_next_sunday)).starts_at
      assert_equal "Lessons can only be moved in HiCoach. We've put Tennis Lesson with Priya back as it was.", notices.sole.data["line"]
    end
  end

  test "the whole calendar deleted: it is made again with every event, and nobody is told" do
    google do |fake|
      write
      first = calendar
      count = fake.titles(first).size
      fake.coach_deletes_calendar(first)
      write

      assert_not_equal first, calendar
      assert_equal count, fake.titles(calendar).size
      assert_empty notices
    end
  end

  test "Google makes the calendar and then fails: the next run shows and uses that one, and makes no second" do
    google do |fake|
      fake.stub(:show_calendar, ->(*) { raise GoogleCalendar::Unavailable, "Google answered 503" }) do
        2.times { assert_raises(GoogleCalendar::Unavailable) { write } }
      end
      assert_empty fake.shown
      write

      assert_equal [ calendar ], fake.made.keys
      assert_equal [ calendar ], fake.shown
      assert_includes fake.titles(calendar), "[HiCoach] Tennis Lesson with Marcus"
    end
  end

  test "a lesson that is over keeps its event" do
    google do |fake|
      write
      write(t("2026-12-12 13:00"))
      assert_includes fake.titles(calendar), "[HiCoach] Tennis Lesson with Marcus"
      assert_nil connection.calendar_events.find_by(record_id: lessons(:marcus_today).id)
    end
  end

  test "an event the coach makes repeat is put back as the one lesson, and the coach is told once" do
    google do |fake|
      write
      before = fake.titles(calendar)
      row = connection.calendar_events.find_by!(record_id: lessons(:marcus_today).id)
      fake.coach_repeats(calendar, row.google_event_id)
      2.times { write }

      event = event_for(lessons(:marcus_today))
      assert_equal [ false, "confirmed", t("2026-12-12 09:00") ], [ event.repeats, event.status, event.starts_at ]
      assert_equal before, fake.titles(calendar)
      assert_equal "Lessons can only be moved in HiCoach. We've put Tennis Lesson with Marcus back as it was.", notices.sole.data["line"]
    end
  end

  test "saving a lesson brings the calendar up to date in the background, only for a coach with a calendar HiCoach can write to" do
    lessons(:marcus_today).update!(title: "Serve practice")
    assert_no_enqueued_jobs(only: CalendarEventsJob)

    google do
      assert_enqueued_with(job: CalendarEventsJob, args: [ connection.id ]) { lessons(:marcus_today).update!(title: "Volleys") }
      assert_no_enqueued_jobs(only: CalendarEventsJob) { lessons(:mei_nina_confirmed).update!(title: "Hers") }

      connection.update!(access_lost_at: now, refresh_token: nil)
      assert_no_enqueued_jobs(only: CalendarEventsJob) { lessons(:marcus_today).update!(title: "Lobs") }
    end
  end

  test "the job writes the lessons; a connection that lost its access is left alone" do
    google do |fake|
      travel_to(now) { perform_enqueued_jobs { CalendarEventsJob.perform_later(connection.id) } }
      assert_includes fake.titles(calendar), "[HiCoach] Tennis Lesson with Marcus"

      fake.down = true
      assert_nothing_raised { travel_to(now) { CalendarEventsJob.perform_now(connection.id) } }
    end
  end

  test "disconnecting takes the lessons still to come out of Google Calendar" do
    google do |fake|
      write
      made = calendar
      travel_to(now) { GoogleCalendar::Disconnect.new(daniel).call(now: now) }
      assert_empty fake.titles(made)
      assert_empty CalendarEvent.all
    end
  end

  test "disconnecting takes several lessons away at a time, and asks again for one Google refused for asking too fast" do
    google do |fake|
      write
      made = calendar
      many = connection.calendar_events.count { _1.starts_at > now }
      assert_operator many, :>, 4
      asked = Queue.new
      together = Concurrent::AtomicFixnum.new
      most = Concurrent::AtomicFixnum.new
      delete = fake.method(:delete_event)
      slow = lambda do |*given|
        most.update { |seen| [ seen, together.increment ].max }
        sleep 0.05
        raise GoogleCalendar::Unavailable, "Google answered 403" if asked.push(given.last).size == 2

        delete.call(*given)
      ensure
        together.decrement
      end
      fake.stub(:delete_event, slow) { travel_to(now) { GoogleCalendar::Disconnect.new(daniel).call(now: now) } }

      assert_equal 4, most.value
      assert_equal many + 1, asked.size
      assert_empty fake.titles(made)
    end
  end

  test "disconnecting while Google never answers ends in time for the person waiting, and gives up the access" do
    google do |fake|
      write
      limits = Queue.new
      hangs = lambda do |*|
        limits << GoogleCalendar.seconds_left
        raise GoogleCalendar::Unavailable, "Google took too long"
      end
      fake.stub(:delete_event, hangs) { fake.stub(:revoke, hangs) { GoogleCalendar::Disconnect.new(daniel).call(now: now) } }

      seen = Array.new(limits.size) { limits.pop }
      assert_equal 5, seen.size, "each asks once, then the access"
      assert(seen.all? { _1 && _1 <= 8 })
      assert_not CalendarConnection.exists?(user: daniel)
    end
  end

  test "a calendar Google answers slowly for is left after a minute; what was written stays, and the next run writes the rest" do
    google do |fake|
      limits = []
      really_insert = fake.method(:insert_event)
      slow = lambda do |*args|
        limits << GoogleCalendar.seconds_left
        raise GoogleCalendar::Unavailable, "Google took too long" if limits.size > 1

        really_insert.call(*args)
      end
      fake.stub(:insert_event, slow) { CalendarEventsJob.perform_now(connection.id, now: now) }
      assert_equal 2, limits.size
      assert(limits.all? { _1 && _1 <= 60 })
      assert_equal 1, connection.calendar_events.count

      CalendarEventsJob.perform_now(connection.id, now: now)
      titles = fake.titles(calendar)
      assert_operator titles.size, :>, 1
      assert_equal connection.calendar_events.count, titles.size
    end
  end

  # HiCoach can't clear the calendar while Google is down or once its access has gone, and Google can make an
  # event although its answer never comes.
  test "events HiCoach no longer knows are taken away, so no lesson is there twice; the coach's own stay" do
    google do |fake|
      write
      titles = fake.titles(calendar)
      made = calendar
      own = GoogleCalendar::Event.new(id: "own", status: "confirmed", summary: "Buy balls", location: nil, description: nil,
                                      starts_at: t("2026-12-13 12:00"), ends_at: t("2026-12-13 13:00"))
      fake.made[made]["own"] = own

      fake.down = true
      GoogleCalendar::Disconnect.new(daniel).call(now: now)
      fake.down = false
      lessons(:marcus_today).update!(status: "cancelled")
      GoogleCalendar::Connect.new(daniel, code: "c", now: now).call
      again = daniel.calendar_connections.sole
      assert_equal made, again.hicoach_calendar_id
      2.times { GoogleCalendar::WriteLessons.new(again.reload, now: now).call }
      assert_equal (titles - [ "[HiCoach] Tennis Lesson with Marcus" ] + [ "Buy balls" ]).sort, fake.titles(made).sort
      assert_empty notices
    end
  end

  test "two logins sharing one Google account each keep their lessons in it" do
    google do |fake|
      write
      lisa = CalendarConnection.create!(user: users(:lisa), provider: "google", google_account: connection.google_account, access_token: "a", refresh_token: "r",
                                       token_expires_at: t("2027-12-31 00:00"), hicoach_calendar_id: calendar)
      before = fake.titles(calendar)
      GoogleCalendar::WriteLessons.new(lisa, now: now).call
      both = fake.titles(calendar)
      assert_operator both.size, :>, before.size
      write
      assert_equal both, fake.titles(calendar)
      assert_empty notices
    end
  end

  # Lisa's connection to Daniel's Google account, with the HiCoach calendar he has.
  def lisa_shares_it
    calendar_connections(:lisa).destroy!
    lisa = CalendarConnection.create!(user: users(:lisa), google_account: connection.google_account, access_token: "a", refresh_token: "hers",
                                      token_expires_at: t("2027-12-31 00:00"), hicoach_calendar_id: calendar)
    GoogleCalendar::WriteLessons.new(lisa, now: now).call
    lisa
  end

  test "two logins on one Google account: the first to disconnect takes only their own lessons, and Google's permission goes with the last" do
    google do |fake|
      write
      made = calendar
      lisa = lisa_shares_it
      assert_equal "gone", GoogleCalendar::Disconnect.new(daniel).call(now: now)
      assert_empty fake.revoked, "Lisa still uses it"
      assert_not CalendarConnection.exists?(user: daniel)
      assert_equal lisa.calendar_events.count, fake.titles(made).size
      assert fake.titles(made).all? { _1.end_with?("with Daniel") }, "hers stay"

      assert_equal "gone", GoogleCalendar::Disconnect.new(users(:lisa)).call(now: now)
      assert_equal [ "hers" ], fake.revoked
      assert_empty fake.titles(made)
    end
  end

  test "a login on the same account that lost its access, and accounts Google gave no name, don't keep the permission" do
    google do |fake|
      write
      lisa_shares_it.lose_access!(now)
      GoogleCalendar::Disconnect.new(daniel).call(now: now)
      assert_equal [ "ref" ], fake.revoked
      GoogleCalendar::Disconnect.new(users(:lisa)).call(now: now)

      %i[daniel lisa].each do |name|
        CalendarConnection.create!(user: users(name), google_account: GoogleCalendar::Connect::UNNAMED, access_token: "a", refresh_token: "#{name}-ref",
                                   token_expires_at: t("2027-12-31 00:00"))
      end
      GoogleCalendar::Disconnect.new(daniel).call(now: now)
      assert_equal [ "ref", "daniel-ref" ], fake.revoked
    end
  end

  test "unticking a box on Google's page doesn't end the access a login on that account has" do
    google do |fake|
      calendar_connections(:lisa).destroy!
      [ GoogleCalendar::SCOPES.first(2), GoogleCalendar::SCOPES.last(1) ].each do |ticked|
        fake.scopes = ticked
        assert_equal "not_allowed", GoogleCalendar::Connect.new(daniel, code: "c", now: now).call
      end
      # Lisa, on his account: Google says whose it is only with the list of calendars.
      fake.scopes = GoogleCalendar::SCOPES.first(2)
      connection.update!(google_account: GoogleCalendar::Fake::MAIN)
      assert_equal "not_allowed", GoogleCalendar::Connect.new(users(:lisa), code: "c", now: now).call
      assert_empty fake.revoked

      fake.scopes = GoogleCalendar::SCOPES.last(1)
      assert_equal "not_allowed", GoogleCalendar::Connect.new(users(:lisa), code: "c", now: now).call
      assert_equal 1, fake.revoked.size
    end
  end

  test "disconnecting while Google is down says the lessons are left, and keeps nothing to go back with" do
    google do |fake|
      write
      fake.down = true
      assert_equal "left", GoogleCalendar::Disconnect.new(daniel).call(now: now)
      assert_not CalendarConnection.exists?(user: daniel)
      assert_equal "gone", GoogleCalendar::Disconnect.new(daniel).call(now: now), "nothing was connected"
    end
  end

  test "another Google account: connecting says where the lessons in the first one are" do
    google do |fake|
      write
      lisa_shares_it
      fake.calendar_list = [ GoogleCalendar::Calendar.new(id: "daniel.work@example", name: "Work", main: true) ]
      fake.stub(:delete_event, ->(*) { raise GoogleCalendar::Unavailable, "down" }) do
        assert_equal "connected_soon", GoogleCalendar::Connect.new(daniel, code: "c", now: now).call
      end
      # Nothing of Daniel's was in the second yet.
      fake.calendar_list = [ GoogleCalendar::Calendar.new(id: "daniel.third@example", name: "Third", main: true) ]
      assert_equal "connected", GoogleCalendar::Connect.new(daniel, code: "c", now: now).call
    end
  end

  test "Google's access already gone: the lessons are left; the calendar deleted at Google: they are gone" do
    google do |fake|
      write
      made = calendar
      connection.lose_access!(now)
      assert_equal "left", GoogleCalendar::Disconnect.new(daniel).call(now: now)

      GoogleCalendar::Connect.new(daniel, code: "c", now: now).call
      GoogleCalendar::WriteLessons.new(daniel.calendar_connections.sole, now: now).call
      fake.coach_deletes_calendar(made)
      assert_equal "gone", GoogleCalendar::Disconnect.new(daniel).call(now: now)
    end
  end

  test "Google down, with another login on the account: its next run takes the lessons away" do
    google do |fake|
      write
      made = calendar
      lisa = lisa_shares_it
      hers = lisa.calendar_events.count
      fake.down = true
      assert_equal "soon", GoogleCalendar::Disconnect.new(daniel).call(now: now)
      fake.down = false
      GoogleCalendar::WriteLessons.new(lisa.reload, now: now).call
      assert_equal hers, fake.titles(made).size
    end
  end

  test "a no-show the coach agrees to takes the lesson out; one they deny, and weather that stops it, leave it as it was" do
    google do
      write
      chloe = lessons(:chloe_today)
      at = chloe.starts_at + 15.minutes
      report = -> { NoShows::Report.new(users(:lisa), chloe.reload, now: at).call }
      report.call
      write(at)
      booked = [ chloe.starts_at, chloe.ends_at ]
      assert_equal booked, event_for(chloe).then { [ _1.starts_at, _1.ends_at ] }

      NoShows::Answer.new(chloe.reload, agree: false, now: at, by: daniel).call
      write(at)
      assert_equal booked, event_for(chloe).then { [ _1.starts_at, _1.ends_at ] }

      NoShowReport.delete_all
      Weather::Report.new(coach_profiles(:daniel), chloe.reload, stopped_at: at, now: at).call
      write(at)
      assert_equal booked, event_for(chloe).then { [ _1.starts_at, _1.ends_at ] }

      WeatherReport.delete_all
      report.call
      NoShows::Answer.new(chloe.reload, agree: true, now: at, by: daniel).call
      write(at)
      assert_nil connection.calendar_events.find_by(record_id: chloe.id)
      assert_empty notices
    end
  end

  test "a person with no lessons who deletes the HiCoach calendar isn't given it again" do
    google do |fake|
      nobody = User.create!(email: "wei@example.sg", name: "Wei Ling", roles: %w[student])
      empty = CalendarConnection.create!(user: nobody, provider: "google", google_account: "wei@gmail.example", access_token: "a", refresh_token: "r",
                                         token_expires_at: t("2027-12-31 00:00"), hicoach_calendar_id: "deleted")
      GoogleCalendar::WriteLessons.new(empty, now: now).call
      assert_empty fake.made
    end
  end

  test "connecting the same account again uses the HiCoach calendar already there, which never blocks lesson times" do
    google do |fake|
      fake.made["hicoach-old@group.calendar.example"] = {}
      connection.destroy!
      GoogleCalendar::Connect.new(daniel, code: "c", now: now).call

      again = daniel.calendar_connections.sole
      assert_equal "hicoach-old@group.calendar.example", again.hicoach_calendar_id
      assert_not_includes again.calendars.map { _1["id"] }, "hicoach-old@group.calendar.example"
    end
  end
end
