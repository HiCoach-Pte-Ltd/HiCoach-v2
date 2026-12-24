require "test_helper"

# What the iPhone's HiCoach calendar holds (slice 9, piece 2; spec, "Google Calendar sync", "Slice 9's
# choices"): the phone sends the events HiCoach wrote there, and HiCoach answers what to write and
# remove, by GoogleCalendar::WriteLessons's rules. Sat 12 Dec 2026, 8:45 am. Daniel's lessons to come:
# Marcus at 9:00 today, Chloe's backhand at 11:00 (Lisa pays), Priya and Alex tomorrow. Google's keys are
# not set: nothing here needs them.
class Api::V1::CalendarPhoneSyncTest < ActionDispatch::IntegrationTest
  PHONE = "iphone-7f3c2a91-made-up".freeze

  def now = t("2026-12-12 08:45")
  def body = response.parsed_body
  def nothing_to_do = { "make_calendar" => false, "put" => [], "remove" => [] }
  def notices(name) = Notification.where(user: users(name), kind: "calendar_event_restored")
  def connection_of(name) = users(name).calendar_connections.iphone.sole

  setup { CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000) }

  def on_iphone(name)
    token = sign_in(name)
    put "/api/v1/calendar/phone", params: { phone_id: PHONE, replace: true }, headers: bearer(token), as: :json
    assert_response :ok
    token
  end

  def sync(token, events: [], found: true, phone_id: PHONE, at: now)
    travel_to(at) do
      post "/api/v1/calendar/phone/sync", params: { phone_id: phone_id, calendar_found: found, events: events },
                                          headers: bearer(token), as: :json
    end
  end

  # What the phone holds after doing what the answer says: key => event.
  def apply(held, answer = body)
    held = answer["make_calendar"] ? {} : held.dup
    answer["put"].each { held[_1["key"]] = _1 }
    answer["remove"].each { held.delete(_1) }
    held
  end

  # The person's phone after a first sync it carried out in full, and a second that saw it all.
  def synced(token)
    sync(token, found: false)
    held = apply({})
    sync(token, events: held.values)
    assert_equal nothing_to_do, body
    held
  end

  def key_of(held, title) = held.values.find { _1["title"] == title }.fetch("key")

  def make_class(starts_at)
    group_class = GroupClass.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), starts_at: t(starts_at),
                                     ends_at: t(starts_at) + 90.minutes, location_name: "Kallang Tennis Centre", capacity: 6,
                                     min_students: 2, rates: (2..6).to_h { [ _1.to_s, 5000 ] })
    %i[chloe alex].each { GroupClassPlace.create!(group_class: group_class, learner: learners(_1), payer: users(_1 == :chloe ? :lisa : :alex)) }
    group_class
  end

  test "a first sync makes the calendar with every lesson and class to come, in Google's words; sent twice it answers the same" do
    token = on_iphone(:daniel)
    group_class = make_class("2026-12-14 18:00")
    sync(token, found: false)

    assert_response :ok
    first = body
    assert_equal [ true, [] ], [ first["make_calendar"], first["remove"] ]
    drafts = travel_to(now) { GoogleCalendar::Events.new(coach_profiles(:daniel), from: now, to: now + 12.weeks).call }
    assert_equal drafts.values.map(&:summary).sort, first["put"].pluck("title").sort
    assert_includes first["put"].pluck("title"), "[HiCoach] Tennis Group Class with Chloe and Alex"
    marcus = first["put"].find { _1["title"] == "[HiCoach] Tennis Lesson with Marcus" }
    assert_equal({ "location" => "Farrer Park Tennis Centre", "starts_at" => "2026-12-12T09:00:00+08:00", "ends_at" => "2026-12-12T10:00:00+08:00",
                   "notes" => "Booked with HiCoach. To move or cancel this lesson, open it in HiCoach: " \
                              "https://coach.hicoach.app/#/lessons/#{lessons(:marcus_today).id}\n\nDeleting it here doesn't cancel the lesson." },
                 marcus.except("key", "title"))
    assert_includes first["put"].find { _1["title"].include?("Group Class") }["notes"], "#/classes/#{group_class.id}"

    sync(token, found: false)
    assert_equal first, body

    sync(token, events: apply({}, first).values)
    assert_equal nothing_to_do, body
    assert_empty notices(:daniel)
  end

  test "an event Daniel deletes on his iPhone is put back, and he is told once" do
    token = on_iphone(:daniel)
    held = synced(token)
    marcus = held.values.find { _1["title"] == "[HiCoach] Tennis Lesson with Marcus" }

    2.times do
      sync(token, events: held.except(marcus["key"]).values)
      assert_equal({ "make_calendar" => false, "put" => [ marcus ], "remove" => [] }, body)
    end
    notice = notices(:daniel).sole
    assert_equal lessons(:marcus_today), notice.lesson
    assert_equal "Lessons can only be cancelled in HiCoach. We've put Tennis Lesson with Marcus back in your calendar.", notice.data["line"]

    sync(token, events: apply(held.except(marcus["key"])).values)
    assert_equal nothing_to_do, body
  end

  test "an event Daniel moves on his iPhone is put back as it was, and he is told" do
    token = on_iphone(:daniel)
    held = synced(token)
    priya = held.fetch(key_of(held, "[HiCoach] Tennis Lesson with Priya"))

    sync(token, events: held.merge(priya["key"] => priya.merge("starts_at" => "2026-12-13T10:00:00+08:00", "ends_at" => "2026-12-13T11:00:00+08:00")).values)

    assert_equal [ priya ], body["put"]
    assert_equal "Lessons can only be moved in HiCoach. We've put Tennis Lesson with Priya back as it was.", notices(:daniel).sole.data["line"]
  end

  test "a lesson moved or cancelled in HiCoach comes back as put or remove, and nobody is told" do
    token = on_iphone(:daniel)
    held = synced(token)
    lessons(:priya_next_sunday).update!(starts_at: t("2026-12-13 15:00"), ends_at: t("2026-12-13 16:00"))
    lessons(:alex_next_sunday).update!(status: "cancelled")

    sync(token, events: held.values)

    priya = key_of(held, "[HiCoach] Tennis Lesson with Priya")
    assert_equal [ [ priya, "2026-12-13T15:00:00+08:00" ] ], body["put"].map { [ _1["key"], _1["starts_at"] ] }
    assert_equal [ key_of(held, "[HiCoach] Tennis Lesson with Alex") ], body["remove"]
    assert_empty notices(:daniel)
    sync(token, events: apply(held).values)
    assert_equal nothing_to_do, body
  end

  test "a no-show Daniel agrees to takes the lesson off both iPhones; weather that stops one leaves it" do
    phones = %i[daniel lisa].to_h { [ _1, on_iphone(_1) ] }
    held = phones.transform_values { synced(_1) }
    chloe = lessons(:chloe_today)
    at = chloe.starts_at + 15.minutes
    keys = { daniel: key_of(held[:daniel], "[HiCoach] Chloe's backhand with Chloe"), lisa: key_of(held[:lisa], "[HiCoach] Chloe's backhand with Daniel") }

    travel_to(at) { Weather::Report.new(coach_profiles(:daniel), chloe, stopped_at: at, now: at).call }
    phones.each do |name, token|
      sync(token, events: held[name].values, at: at)
      assert_equal nothing_to_do, body
    end

    WeatherReport.delete_all
    travel_to(at) do
      NoShows::Report.new(users(:lisa), chloe.reload, now: at).call
      NoShows::Answer.new(chloe.reload, agree: true, now: at, by: users(:daniel)).call
    end
    phones.each do |name, token|
      sync(token, events: held[name].values, at: at)
      assert_equal nothing_to_do.merge("remove" => [ keys[name] ]), body
      assert_empty notices(name)
    end
  end

  test "Lisa's event she deletes stays deleted, even when the lesson moves, and nobody is told" do
    lesson = create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-16 16:00"), ends_at: t("2026-12-16 17:00"))
    token = on_iphone(:lisa)
    held = synced(token)
    key = key_of(held, "[HiCoach] Chloe's Tennis Lesson with Daniel")

    2.times do
      sync(token, events: held.except(key).values)
      assert_equal nothing_to_do, body
    end
    lesson.update!(starts_at: t("2026-12-16 17:00"), ends_at: t("2026-12-16 18:00"))
    sync(token, events: held.except(key).values)
    assert_equal nothing_to_do, body
    assert_empty notices(:lisa)
  end

  test "Lisa's event she changes is left as she made it until the lesson changes" do
    lesson = create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-16 16:00"), ends_at: t("2026-12-16 17:00"))
    token = on_iphone(:lisa)
    held = synced(token)
    key = key_of(held, "[HiCoach] Chloe's Tennis Lesson with Daniel")
    held[key] = held[key].merge("title" => "Chloe tennis, bring water")

    sync(token, events: held.values)
    assert_equal nothing_to_do, body

    lesson.update!(starts_at: t("2026-12-16 17:00"), ends_at: t("2026-12-16 18:00"))
    sync(token, events: held.values)
    assert_equal [ [ key, "[HiCoach] Chloe's Tennis Lesson with Daniel", "2026-12-16T17:00:00+08:00" ] ],
                 body["put"].map { _1.values_at("key", "title", "starts_at") }
    assert_empty notices(:lisa)
  end

  test "a phone that wrote only part of an answer gets the rest again, with no notice and nothing taken as deleted" do
    daniel = on_iphone(:daniel)
    sync(daniel, found: false)
    first = body["put"]
    marcus = first.find { _1["title"] == "[HiCoach] Tennis Lesson with Marcus" }
    sync(daniel, events: first - [ marcus ])
    assert_equal({ "make_calendar" => false, "put" => [ marcus ], "remove" => [] }, body)

    held = apply((first - [ marcus ]).index_by { _1["key"] })
    lessons(:priya_next_sunday).update!(starts_at: t("2026-12-13 15:00"), ends_at: t("2026-12-13 16:00"))
    sync(daniel, events: held.values)
    moved = body["put"]
    sync(daniel, events: held.values) # the move wasn't written
    assert_equal moved, body["put"]
    assert_empty notices(:daniel)

    lisa = on_iphone(:lisa)
    sync(lisa, found: false)
    everything = body["put"]
    assert_not_empty everything
    sync(lisa, events: [])
    assert_equal({ "make_calendar" => false, "put" => everything, "remove" => [] }, body)
    assert_not connection_of(:lisa).calendar_events.exists?(written: GoogleCalendar::WriteLessons::DELETED)
  end

  test "a lesson cancelled before the phone wrote it is only removed, never put again" do
    token = on_iphone(:daniel)
    sync(token, found: false)
    alex = key_of(apply({}), "[HiCoach] Tennis Lesson with Alex")
    lessons(:alex_next_sunday).update!(status: "cancelled")

    sync(token, events: [])

    assert_equal [ alex ], body["remove"]
    assert_not_includes body["put"].pluck("key"), alex
    assert_not connection_of(:daniel).calendar_events.exists?(record_id: lessons(:alex_next_sunday).id)
  end

  test "two syncs in a row, the second sending back what was put, clear unseen; a later deletion is then put back with a notice" do
    token = on_iphone(:daniel)
    sync(token, found: false)
    assert connection_of(:daniel).calendar_events.all?(&:unseen)
    held = apply({})
    sync(token, events: held.values)
    assert_equal nothing_to_do, body
    assert_not connection_of(:daniel).calendar_events.exists?(unseen: true)

    marcus = held.values.find { _1["title"] == "[HiCoach] Tennis Lesson with Marcus" }
    sync(token, events: held.except(marcus["key"]).values)
    assert_equal [ marcus ], body["put"]
    assert_equal 1, notices(:daniel).count
  end

  test "turned off and on again, a sync with the old calendar makes a new one with every lesson, and takes no old key away" do
    token = on_iphone(:daniel)
    held = synced(token)
    delete "/api/v1/calendar/phone", headers: bearer(token)
    token = on_iphone(:daniel)

    sync(token, events: held.values)

    assert_equal true, body["make_calendar"]
    assert_equal held.values.pluck("title").sort, body["put"].pluck("title").sort
    assert_empty body["put"].pluck("key") & held.keys
    assert_empty body["remove"]
    assert_empty notices(:daniel)
  end

  test "text the iPhone gives back with other line endings or a trailing newline is as HiCoach wrote it" do
    token = on_iphone(:daniel)
    held = synced(token)
    marcus = held.fetch(key_of(held, "[HiCoach] Tennis Lesson with Marcus"))
    tidied = marcus.merge("notes" => "#{marcus['notes'].gsub("\n", "\r\n")}\n", "title" => "#{marcus['title']}  ")

    sync(token, events: held.merge(marcus["key"] => tidied).values)

    assert_equal nothing_to_do, body
    assert_empty notices(:daniel)
  end

  test "the notice says Apple Calendar for an iPhone" do
    token = on_iphone(:daniel)
    held = synced(token)
    sync(token, events: held.except(key_of(held, "[HiCoach] Tennis Lesson with Marcus")).values)

    notice = notices(:daniel).sole
    assert_equal "iphone", notice.data["calendar"]
    assert_equal "Back in your Apple Calendar", Push::Words.new(notice).message.title
    travel_to(now) { get "/api/v1/notifications", headers: bearer(token) }
    listed = body["notifications"].find { _1["id"] == notice.id }
    assert_equal [ "Back in your Apple Calendar", "Lessons can only be cancelled in HiCoach. We've put Tennis Lesson with Marcus back in your calendar." ],
                 listed.values_at("title", "body")
  end

  test "Lisa sending Daniel's phone_id from her own sign-in is not found, and Daniel's calendar is as it was" do
    daniel = on_iphone(:daniel)
    synced(daniel)
    before = connection_of(:daniel).calendar_events.order(:google_event_id).pluck(:google_event_id, :written, :unseen)
    lisa = sign_in(:lisa)

    sync(lisa, found: false)

    assert_equal [ 404, "not_found" ], [ response.status, body.dig("error", "code") ]
    assert_equal before, connection_of(:daniel).calendar_events.order(:google_event_id).pluck(:google_event_id, :written, :unseen)
    assert_equal PhoneCalendars::Phone::CALENDAR, connection_of(:daniel).hicoach_calendar_id
  end

  test "the calendar deleted on the iPhone is made again with every event, and nobody is told" do
    token = on_iphone(:daniel)
    held = synced(token)

    sync(token, found: false, events: held.values)

    assert_equal true, body["make_calendar"]
    assert_equal held.values.sort_by { _1["key"] }, body["put"].sort_by { _1["key"] }
    assert_empty notices(:daniel)
  end

  test "a key HiCoach never made is left alone, and the event of a lesson that is over stays" do
    token = on_iphone(:daniel)
    held = synced(token)
    stranger = { "key" => "a1b2c3d4e5f6a1b2c3d4e5f6a1b2c3d4", "title" => "[HiCoach] Tennis Lesson with Bob", "location" => nil, "notes" => nil,
                 "starts_at" => "2026-12-14T10:00:00+08:00", "ends_at" => "2026-12-14T11:00:00+08:00" }

    sync(token, events: held.values + [ stranger ])
    assert_equal nothing_to_do, body

    sync(token, events: held.values, at: t("2026-12-12 13:00"))
    assert_equal nothing_to_do, body, "Marcus's and Chloe's lessons this morning keep their events"
  end

  test "a text longer than it can be is cut, not refused, so it isn't as HiCoach wrote it and is put back" do
    token = on_iphone(:daniel)
    held = synced(token)
    marcus = held.fetch(key_of(held, "[HiCoach] Tennis Lesson with Marcus"))
    taken = nil
    real = PhoneCalendars::Phone.method(:new)
    keep = ->(connection, **rest) { real.call(connection, **rest).tap { taken = rest[:events] } }

    PhoneCalendars::Phone.stub(:new, keep) do
      sync(token, events: held.merge(marcus["key"] => marcus.merge("notes" => marcus["notes"] + ("x" * 20_000))).values)
    end

    assert_response :ok
    assert_equal 10_000, taken.fetch(marcus["key"]).description.size
    assert_equal [ marcus ], body["put"]
    assert_equal 1, notices(:daniel).count
  end

  test "only the sign-in that turned it on may sync: another login, another sign-in, and one turned off are not found" do
    daniel = on_iphone(:daniel)
    synced(daniel)

    [ sign_in(:lisa), sign_in(:daniel) ].each do |token|
      sync(token, found: false)
      assert_equal [ 404, "not_found" ], [ response.status, body.dig("error", "code") ]
    end
    delete "/api/v1/calendar/phone", headers: bearer(daniel)
    sync(daniel)
    assert_response :not_found

    sync("not-a-token")
    assert_response :unauthorized
  end

  test "input the app should never send is refused, says what is wrong, and changes nothing" do
    token = on_iphone(:daniel)
    good = { key: "a1b2c3d4", title: "Dentist", location: nil, notes: nil, starts_at: "2026-12-14T10:00:00+08:00", ends_at: "2026-12-14T11:00:00+08:00" }
    {
      { phone_id: "short" } => "phone_id",
      { calendar_found: nil } => "calendar_found",
      { calendar_found: "yes" } => "calendar_found",
      { events: nil } => "events is a list",
      { events: "Dentist" } => "events is a list",
      { events: [ good ] * 2_001 } => "2,000",
      { events: [ "Dentist" ] } => "nothing else",
      { events: [ good.except(:key) ] } => "nothing else",
      { events: [ good.merge(attendees: [ "Dentist" ]) ] } => "nothing else",
      { events: [ good.merge(key: nil) ] } => "key is text",
      { events: [ good.merge(key: 5) ] } => "key is text",
      { events: [ good.merge(title: { "a" => "Dentist" }) ] } => "key is text",
      { events: [ good.merge(starts_at: "tomorrow") ] } => "ISO 8601"
    }.each do |bad, words|
      travel_to(now) do
        post "/api/v1/calendar/phone/sync", params: { phone_id: PHONE, calendar_found: true, events: [] }.merge(bad),
                                            headers: bearer(token), as: :json
      end
      assert_equal [ 422, "invalid_phone_calendar" ], [ response.status, body.dig("error", "code") ], bad.inspect.first(80)
      assert_includes body.dig("error", "message"), words, bad.inspect.first(80)
      assert_not_includes response.body, "Dentist"
    end
    assert_equal [ nil, 0 ], [ connection_of(:daniel).hicoach_calendar_id, connection_of(:daniel).calendar_events.count ]
  end

  test "the logs hide the events" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_equal({ "events" => "[FILTERED]", "phone_id" => PHONE }, filter.filter("events" => [ { "title" => "x" } ], "phone_id" => PHONE))
  end
end
