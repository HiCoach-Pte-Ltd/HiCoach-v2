require "test_helper"

# The list of notices and the bell's number (slice 8, piece 12; NoticeList): GET /api/v1/notifications,
# GET /api/v1/notifications/unread and POST /api/v1/notifications/:id/read.
class NotificationsApiTest < ActionDispatch::IntegrationTest
  def daniel = users(:daniel)
  def lisa = users(:lisa)
  def today = lessons(:marcus_today)
  def now = t("2026-12-12 08:45")

  # A notice recorded at [at], with words that need no record: a withdrawal paid, to the coach.
  def paid(user = daniel, at: now, amount: 8000)
    Notification.create!(user: user, kind: "payout_paid", data: { amount_cents: amount, bank_account: "DBS account ending 1234" },
                         created_at: at)
  end

  def ask(verb, path, as: :daniel, **params)
    travel_to(now) { public_send(verb, path, params: params, headers: auth(as)) }
    response.parsed_body
  end

  def list(as: :daniel, **params) = ask(:get, "/api/v1/notifications", as: as, **params)
  def unread(as: :daniel) = ask(:get, "/api/v1/notifications/unread", as: as)["unread"]
  def read(id, as: :daniel) = ask(:post, "/api/v1/notifications/#{id}/read", as: as)

  test "signed out is 401 on each" do
    notice = paid
    get "/api/v1/notifications"
    assert_response :unauthorized
    get "/api/v1/notifications/unread"
    assert_response :unauthorized
    post "/api/v1/notifications/#{notice.id}/read"
    assert_response :unauthorized
    assert_nil notice.reload.read_at
  end

  test "a switched-off account is told why, and reads nothing" do
    paid
    headers = auth(:daniel)
    daniel.update_columns(switched_off_at: Time.current)
    get "/api/v1/notifications", headers: headers
    assert_response :unauthorized
    assert_equal Identity::Access::CODE, response.parsed_body.dig("error", "code")
  end

  # news_mark: a student's app in a browser reads its open screens again when it changes (docs/api/README.md).
  test "the number comes with the mark of the login's news, which changes with each new notice and only then" do
    mark = -> { ask(:get, "/api/v1/notifications/unread", as: :lisa).fetch("news_mark") }
    before = mark.call
    assert_match(/\A\h{32}\z/, before)
    paid(daniel)
    assert_equal before, mark.call, "someone else's"
    notice = paid(lisa)
    after = mark.call
    assert_not_equal before, after
    read(notice.id, as: :lisa)
    assert_equal after, mark.call, "reading one is no news"
    # A notice that comes while this is answered isn't missed: the next mark is another.
    NoticeList.stub(:unread, ->(*) { paid(lisa); 1 }) { assert_equal after, mark.call }
    assert_not_equal after, mark.call
  end

  # unread_messages: the number on the student side's Messages tab, once a minute in a browser.
  test "the student side's unread chat messages come along, and a coach's own don't" do
    chat = Conversation.create!(coach_profile: coach_profiles(:daniel), person: users(:lisa))
    said = ->(by) { travel_to(now) { chat.messages.create!(sender: by == "coach" ? daniel : users(:lisa), sent_by: by, body: "Hi") } }
    messages = ->(as) { ask(:get, "/api/v1/notifications/unread", as: as).fetch("unread_messages") }
    before = messages.(:lisa)
    2.times { said.("coach") }
    said.("student")
    assert_equal before + 2, messages.(:lisa)
    assert_equal 0, messages.(:daniel)
    chat.update!(person_read_at: now + 1.minute)
    assert_equal before, messages.(:lisa)
  end

  test "a coach reads the same mark here as with the requests" do
    paid
    here = ask(:get, "/api/v1/notifications/unread").fetch("news_mark")
    assert_equal ask(:get, "/api/v1/coach/requests").fetch("news_mark"), here
  end

  test "each notice has its words, its address, its side and whether it is read, in the shape of the example" do
    notice = paid(at: now - 2.hours)
    body = list
    assert_response :ok
    assert_matches_example "notifications.json", body
    item = body["notifications"].sole
    assert_equal({ "id" => notice.id, "recorded_at" => (now - 2.hours).iso8601, "when" => "6:45 am", "title" => "Withdrawal paid",
                   "body" => "S$80 was paid to your DBS account ending 1234.", "address" => "/wallet", "side" => "coach", "read" => false },
                 item)
    assert_equal({ "next_page" => nil, "unread" => 1 }, body.slice("next_page", "unread"))
  end

  test "only the login's own notices, and a stranger's can't be marked read" do
    mine = paid
    theirs = paid(lisa)
    assert_equal [ mine.id ], list["notifications"].pluck("id")
    assert_equal [ theirs.id ], list(as: :lisa)["notifications"].pluck("id")

    body = read(theirs.id)
    assert_response :not_found
    assert_equal "not_found", body.dig("error", "code")
    assert_nil theirs.reload.read_at
    read("not-an-id")
    assert_response :not_found
  end

  test "only the last 90 days, newest first, with the time as the chat list says it" do
    old = paid(at: now - 91.days)
    edge = paid(at: now - 90.days + 1.minute)
    yesterday = paid(at: now - 1.day)
    first = paid(at: now - 1.hour)
    second = paid(at: now - 1.hour) # the same moment: the larger id first

    body = list
    tie = [ first, second ].sort_by(&:id).reverse.map(&:id)
    assert_equal [ *tie, yesterday.id, edge.id ], body["notifications"].pluck("id")
    assert_equal [ "Yesterday", "13 Sep" ], body["notifications"].last(2).pluck("when")
    assert_equal 4, body["unread"]
    assert_equal 4, unread
    read(old.id)
    assert_response :not_found
  end

  test "30 to a page, with the next page until the last" do
    travel_to(now) { 31.times { paid(at: now - _1.minutes) } }
    first = list
    assert_equal 30, first["notifications"].size
    assert_equal 2, first["next_page"]
    second = list(page: 2)
    assert_equal 1, second["notifications"].size
    assert_nil second["next_page"]
    assert_empty first["notifications"].pluck("id") & second["notifications"].pluck("id")
    assert_equal 31, second["unread"]
  end

  test "a page that isn't a whole number, or is far too large, is answered, not a fault" do
    paid
    assert_equal({ "notifications" => [], "next_page" => nil, "unread" => 1 }, list(page: "99999999999999999999"))
    assert_response :ok
    assert_equal 1, list(page: [ "1" ])["notifications"].size
    assert_response :ok
    assert_equal 1, list(page: "abc")["notifications"].size
    assert_equal 1, list(page: "-3")["notifications"].size
  end

  test "the queries for a page don't grow with its rows" do
    counts = [ 3, 6 ].map do |n|
      Notification.where(user: lisa).delete_all
      n.times do |i|
        lesson = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-19 09:00") + i.days,
                                  ends_at: t("2026-12-19 10:00") + i.days)
        Notification.create!(user: lisa, kind: i.even? ? "booking_accepted" : "booking_declined", lesson: lesson, created_at: now - i.minutes)
      end
      list(as: :lisa) # once first, so what is read once per process isn't counted
      queries = 0
      # Cached ones too: each lesson has the same coach and child, which the query cache would hide.
      count = ->(*, payload) { queries += 1 unless payload[:name] == "SCHEMA" }
      ActiveSupport::Notifications.subscribed(count, "sql.active_record") { list(as: :lisa) }
      assert_equal n, response.parsed_body["notifications"].size
      queries
    end
    assert_equal counts.first, counts.last
  end

  test "opening a row marks it read, and sending it twice changes nothing" do
    notice = paid
    paid
    assert_equal 2, unread

    assert_equal({ "unread" => 1 }, read(notice.id))
    assert_response :ok
    at = notice.reload.read_at
    assert_equal now, at
    travel_to(now + 1.hour) { post "/api/v1/notifications/#{notice.id}/read", headers: auth(:daniel) }
    assert_response :ok
    assert_equal({ "unread" => 1 }, response.parsed_body)
    assert_equal at, notice.reload.read_at
    assert list["notifications"].find { _1["id"] == notice.id }["read"]
  end

  test "a login that is a coach and a parent sees both sides' notices, each with its own side and address" do
    daniel.update!(roles: %w[coach parent])
    son = Learner.create!(name: "Leo")
    lesson = Lesson.create!(coach_profile: coach_profiles(:mei), sport: sports(:tennis), learner: son, payer: daniel,
                            starts_at: t("2026-12-19 09:00"), ends_at: t("2026-12-19 10:00"), status: "confirmed",
                            created_via: "student_booking", rate_cents: 8000, cancellation_window_hours: 24)
    as_parent = Notification.create!(user: daniel, kind: "booking_accepted", lesson: lesson, created_at: now - 1.minute)
    as_coach = paid(at: now - 2.minutes)

    items = list["notifications"]
    assert_equal [ as_parent.id, as_coach.id ], items.pluck("id")
    assert_equal [ [ "student", "/my/lessons/#{lesson.id}", "Leo's lesson is booked" ], [ "coach", "/wallet", "Withdrawal paid" ] ],
                 items.map { _1.values_at("side", "address", "title") }
  end

  test "a notice whose words are gone keeps its row, with a plain line that opens Home on its side" do
    # A no-show report that is gone (taken back and deleted, say): its words are nil.
    gone = Notification.create!(user: daniel, kind: "no_show_reported", lesson: today, created_at: now)
    assert_nil Push::Words.new(gone).message

    item = list["notifications"].sole
    assert_equal [ NoticeList::GONE_TITLE, NoticeList::GONE_BODY, "/home", "coach" ], item.values_at("title", "body", "address", "side")
    assert_equal 1, unread
  end

  test "a coach's notice for both sides keeps the coach side when its lesson is deleted" do
    lesson = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-19 09:00"), ends_at: t("2026-12-19 10:00"))
    notice = travel_to(now - 1.minute) { Notify.record(user: daniel, kind: "lesson_hold_failed", lesson: lesson) }
    assert_equal "coach", notice.side
    lesson.destroy!
    assert_nil notice.reload.lesson_id
    # Daniel is a parent too, so only the side kept on the notice tells it is his as a coach.
    daniel.update!(roles: %w[coach parent])
    GuardianLink.create!(parent: daniel, learner: Learner.create!(name: "Leo"))

    item = list["notifications"].sole
    # It still says what it said when it was sent.
    assert_equal [ "Lesson on Sat 19 Dec is cancelled", "/home", "coach" ], item.values_at("title", "address", "side")
    assert_match "couldn't be held, so the lesson with Chloe on Sat 19 Dec, 9:00 am", item["body"]
  end

  test "a coach's holiday taken off later leaves the first notice as it was sent" do
    holiday = CoachHoliday.create!(coach_profile: coach_profiles(:daniel), starts_on: "2026-12-19", ends_on: "2026-12-20")
    travel_to(now - 1.hour) { Notify.record(user: lisa, kind: "coach_holiday", holiday: holiday, data: { starts_on: "2026-12-19", ends_on: "2026-12-20" }) }
    before = list(as: :lisa)["notifications"].sole
    assert_not_equal NoticeList::GONE_TITLE, before["title"]
    holiday.destroy!

    after = list(as: :lisa)["notifications"].sole
    assert_equal before.values_at("title", "body"), after.values_at("title", "body")
    assert_equal [ "/my/home", "student" ], after.values_at("address", "side")
  end

  test "an older row with no side and its lesson gone is the coach's only for a person with no student side" do
    older = Notification.create!(user: daniel, kind: "lesson_hold_failed", created_at: now)
    assert_equal [ "/home", "coach" ], list["notifications"].sole.values_at("address", "side")

    daniel.update!(roles: %w[coach parent])
    GuardianLink.create!(parent: daniel, learner: Learner.create!(name: "Leo"))
    assert_equal [ older.id, "/my/home", "student" ], list["notifications"].sole.values_at("id", "address", "side")
  end

  test "a notice still says the time it was sent about after the lesson or class moves" do
    asked = create_request(learner: :chloe, payer: lisa, starts_at: t("2026-12-16 09:00"), ends_at: t("2026-12-16 10:00"))
    booked = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-19 09:00"), ends_at: t("2026-12-19 10:00"))
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
    clinic = GroupClasses::Create.new(coach_profiles(:daniel), ActionController::Parameters.new(
      starts_at: "2026-12-18T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2,
      min_students: 2, title: "Beginners' clinic", rates: [ { students: 2, hourly_rate_cents: 6000 } ]
    ), now: now).call
    travel_to(now - 1.hour) do
      Notify.record(user: daniel, kind: "booking_requested", lesson: asked)
      Notify.record(user: lisa, kind: "booking_accepted", lesson: booked)
      Notify.record(user: lisa, kind: "booking_accepted", lesson: booked, data: { group_class_id: clinic.id })
    end

    asked.update!(starts_at: t("2026-12-17 17:00"), ends_at: t("2026-12-17 18:00"))
    booked.update!(starts_at: t("2026-12-20 10:00"), ends_at: t("2026-12-20 11:00"))
    clinic.update!(starts_at: t("2026-12-18 18:00"), ends_at: t("2026-12-18 19:00"))

    assert_equal [ "Lisa Moh asked for a lesson for Chloe on Wed 16 Dec, 9:00 am." ], list["notifications"].pluck("body")
    assert_equal [ "Daniel accepted Chloe's lesson on Sat 19 Dec, 9:00 am.", "Daniel accepted Chloe's class on Fri 18 Dec, 8:00 am." ].sort,
                 list(as: :lisa)["notifications"].pluck("body").sort
  end

  test "a notice recorded before words were kept is worded from the lesson as it is now" do
    lesson = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-19 09:00"), ends_at: t("2026-12-19 10:00"))
    Notification.create!(user: lisa, kind: "booking_accepted", lesson: lesson, side: "student", created_at: now - 1.hour)
    lesson.update!(starts_at: t("2026-12-20 10:00"), ends_at: t("2026-12-20 11:00"))

    assert_equal "Daniel accepted Chloe's lesson on Sun 20 Dec, 10:00 am.", list(as: :lisa)["notifications"].sole["body"]
  end

  test "a lesson cancelled because an account was switched off is listed, though never pushed, without saying whose account" do
    lesson = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-19 09:00"), ends_at: t("2026-12-19 10:00"))
    data = { starts_at: lesson.starts_at.iso8601, weekly: false, learner_name: "Chloe", coach_name: "Daniel Reyes", lessons: [] }
    [ daniel, lisa ].each { Notification.create!(user: _1, kind: SwitchedOff::NOTICE, lesson: lesson, data: data, created_at: now) }

    coach = list["notifications"].sole
    assert_equal [ "Lesson cancelled", "HiCoach cancelled the lesson with Chloe on Sat 19 Dec, 9:00 am. Nothing is charged.",
                   "/lessons/#{lesson.id}", "coach" ], coach.values_at("title", "body", "address", "side")
    family = list(as: :lisa)["notifications"].sole
    assert_equal [ "Lesson cancelled", "HiCoach cancelled Chloe's lesson with Daniel on Sat 19 Dec, 9:00 am. Nothing is charged.",
                   "/my/lessons/#{lesson.id}", "student" ], family.values_at("title", "body", "address", "side")
  end
end
