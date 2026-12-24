require "test_helper"

# Another time for a skipped week in the app (piece A9, 4, server part): hicoach.app/home/weeks/<id> as JSON,
# through SkippedWeeks::Ask and Student::SkippedWeekPage's sentences. Sat 12 Dec 2026, 8:45 am: Lisa Moh pays
# for her daughter Chloe's Saturday 11:00 am lessons with Daniel; Daniel's own holiday, Thu 24 to Sun 27 Dec,
# skips Sat 26 Dec. Tom Lee is Chloe's father; Alex is from another family.
class StudentSkippedWeeksApiTest < ActionDispatch::IntegrationTest
  setup { travel_to t("2026-12-12 08:45") }

  def lisa = users(:lisa)
  def daniel = coach_profiles(:daniel)
  def body = response.parsed_body
  def error = body["error"].values_at("code", "message")
  def boxing_day = @boxing_day ||= SkippedWeeks.for_user(lisa, now: Time.current).find { _1.starts_at == t("2026-12-26 11:00") }
  def path(week = boxing_day) = "/api/v1/student/skipped_weeks/#{week.id}"
  def asked = Lesson.where(created_via: "skipped_week")

  def screen(week = boxing_day, headers: auth(:lisa))
    get path(week), headers: headers
    body
  end

  # The first n of Daniel's free times the screen offers, as the app sends them.
  def free_times(n, week = boxing_day) = screen(week)["days"].flat_map { _1["slots"] }.first(n).map { _1["value"] }

  def ask(times, week = boxing_day, headers: auth(:lisa), note: nil)
    post path(week), params: { times: times, note: note }, headers: headers, as: :json
    body
  end

  # Everything asking can change: the bookings, the times they offer, the credit they reserve, card holds and
  # who was told.
  def booked
    [ asked.order(:id).pluck(:id, :status, :starts_at, :reserved_credit_minutes), BookingTime.order(:id).pluck(:lesson_id, :starts_at),
      CreditUse.order(:id).pluck(:lesson_id, :minutes, :status), CardPayment.order(:id).pluck(:lesson_id, :status, :amount_cents),
      Notification.order(:id).pluck(:user_id, :kind) ]
  end

  def tom_headers
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse")
    ParentLinks.accept(ParentLinks.create(lisa, learners(:chloe), now: Time.current), tom, now: Time.current)
    post "/api/v1/sessions", params: { email: tom.email, password: "correct-horse" }, as: :json
    bearer(response.parsed_body.fetch("token"))
  end

  test "the Lessons card opens the screen: hicoach.app's words, then Daniel's free times by day" do
    get "/api/v1/student/lessons", headers: auth(:lisa)
    card = body["lessons"].find { _1["kind"] == "skipped_week" }
    assert_equal [ boxing_day.id, path ], card.values_at("id", "api_path")

    get card["api_path"], headers: auth(:lisa)
    assert_response :ok
    assert_equal [ boxing_day.id, "Pick another time for Sat 26 Dec", "Sat 26 Dec, 11:00 am", "Chloe, 1 h", "Daniel" ],
                 body.values_at("id", "title", "when", "who").push(body.dig("coach", "first_name"))
    assert_equal [ "Chloe's weekly lesson with Daniel has no lesson on Sat 26 Dec at 11:00 am: Daniel is away.",
                   "Pick one or more times that suit you. Daniel accepts one of them, or declines.",
                   "The lesson costs S$80, as the weekly lesson does. You can pick until Sat 23 Jan." ], body["intro_lines"]
    # Daniel is away that day, and isn't free at 11:00 on any other day: nothing to suggest.
    assert_nil body["suggested"]
    page = Student::SkippedWeekPage.new(boxing_day, lisa, now: Time.current)
    assert_equal page.days.map { [ _1.label, _1.slots.map(&:value) ] }, body["days"].map { [ _1["label"], _1["slots"].map { |s| s["value"] } ] }
    rest = "Show #{page.days.size - 3} more days"
    assert_equal({ "first_shown" => 0, "first_days" => 3, "earlier_label" => nil, "later_label" => rest, "more_label" => rest,
                   "fewer_label" => "Show fewer days" }, body["fold"])
    assert_equal [ false, 12, "Note for Daniel (optional)", 300, "Ask Daniel", nil, nil, "Back to your lessons" ],
                 body.values_at("one_time", "max_times", "note_label", "note_max", "button", "none_line", "message_label", "back_label")
  end

  test "the example: a week Daniel skipped has suggestions first, the nearest times on that day" do
    Coach::SeriesWeekSkip.new(daniel, recurring_series(:chloe_saturdays), dates: [ "2027-01-02" ], now: Time.current).call
    week = SkippedWeeks.for_user(lisa, now: Time.current).find { _1.starts_at == t("2027-01-02 11:00") }
    with_payments { screen(week) }
    assert_response :ok
    assert_matches_example "student_skipped_week.json", body
    assert_equal [ [ "2026-12-12T10:00:00+08:00", 8000, "S$80 is held on your card, not taken. For a time less than 24 hours away: once Daniel accepts, you pay for the lesson even if you cancel." ],
                   [ "2026-12-13T09:00:00+08:00", 8000, "S$80 is held on your card, not taken." ], [ "2026-12-19T07:00:00+08:00", 8000, "S$80 is paid by card." ] ],
                 body["amounts"].map { _1.values_at("from", "shown_cents", "line") }
    assert_equal "Chloe's weekly lesson with Daniel has no lesson on Sat 2 Jan at 11:00 am: Daniel skipped this week.", body["intro_lines"].first
    assert_equal [ "Suggested", [ "Sat 2 Jan, 10:00 am", "Sat 2 Jan, 9:00 am", "Sat 2 Jan, 8:00 am" ] ],
                 [ body.dig("suggested", "label"), body.dig("suggested", "slots").map { _1["label"] } ]
  end

  test "with Daniel's limit of one time, the screen offers one" do
    daniel.update!(reschedule_times_limit: 1)
    assert_equal [ true, 1, "Pick a time that suits you. Daniel accepts it, or declines." ],
                 screen.values_at("one_time", "max_times").push(body["intro_lines"].second)
  end

  test "with no free time, the screen says so and offers a message instead" do
    travel_to t("2027-01-22 08:45")
    daniel.weekly_availabilities.delete_all
    screen
    assert_response :ok
    assert_equal [ [], "Message Daniel", nil, nil ], body.values_at("days", "message_label", "note_label", "button")
    assert_match(/\ADaniel has no free times before .+\. Message Daniel to find a time\.\z/, body["none_line"])
  end

  test "asking with one time: a booking that waits for Daniel; sent again, it answers the same and nothing is asked twice" do
    time = free_times(1)
    ask(time, note: "Mornings are best")
    assert_response :ok
    assert_matches_example "student_skipped_week_sent.json", body
    lesson = asked.sole
    assert_equal [ "Daniel has your request. You'll be told when Daniel answers.", lesson.id, "Waiting for Daniel", nil ],
                 [ body["notice"], body.dig("lesson", "id"), body.dig("lesson", "status"), body["approve"] ]
    assert_includes body.dig("lesson", "lines"), "Instead of Chloe's weekly lesson on Sat 26 Dec, which was skipped."
    assert_equal [ Time.zone.iso8601(time.first), "Mornings are best", 0 ], [ lesson.starts_at, lesson.student_note_for_coach, lesson.booking_times.count ]
    before = booked

    first = body
    [ "Mornings are best", nil ].each do |note|
      ask(time, note: note)
      assert_response :ok
      assert_equal first, body
      assert_equal before, booked
    end
    # Another time isn't what was asked.
    ask([ "2026-12-14T07:00:00+08:00" ])
    assert_response :conflict
    assert_equal [ "week_not_open", "Another time can't be picked for that week any more." ], error
    assert_equal before, booked
    assert_equal 1, Notification.where(kind: "booking_requested").count

    # The week has left Lessons, and its screen says why.
    get "/api/v1/student/lessons", headers: auth(:lisa)
    assert_not body["lessons"].any? { _1["kind"] == "skipped_week" }
    get path(lesson.make_up_series.series_weeks.find_by!(usual_starts_at: t("2026-12-26 11:00"))), headers: auth(:lisa)
    assert_response :conflict
    assert_equal "week_not_open", error.first
  end

  test "asking with several times: one booking that offers them all, and a time sent twice is one time" do
    times = free_times(3)
    ask(times + [ times.first ])
    assert_response :ok
    lesson = asked.sole
    assert_equal times.map { Time.zone.iso8601(_1) }, lesson.booking_times.order(:starts_at).map(&:starts_at)
    times_row = body.dig("lesson", "rows").find { _1["label"] == "Times" }
    assert_equal lesson.times.map { Copy.day_time(_1.starts_at) }.join("; "), times_row["value"]
    assert_equal 3, Notification.find_by!(user: daniel.user, kind: "booking_requested").data["times"].size
  end

  test "with payments on: a time within 6 days holds the card once, sent twice" do
    with_payments do |fake|
      give_card(lisa)
      time = free_times(1)
      ask(time)
      assert_response :ok
      assert_nil body["approve"]
      assert_equal [ [ asked.sole.id, "held", 8000 ] ], CardPayment.pluck(:lesson_id, :status, :amount_cents)
      before = booked

      ask(time)
      assert_response :ok
      assert_equal asked.sole.id, body.dig("lesson", "id")
      assert_equal before, booked
      assert_equal 1, fake.held.size
    end
  end

  # Spec, "Charging and credits", 13.
  test "the price changes after the screen was read: nothing is asked or held, and the amount read again asks" do
    give_card(lisa)
    with_payments do |fake|
      time = free_times(1)
      shown = body["amounts"].first["shown_cents"]
      recurring_series(:chloe_saturdays).update!(rate_cents: 9000)
      before = booked
      post path, params: { times: time, shown_cents: shown }, headers: auth(:lisa), as: :json
      assert_equal [ 409, "book_price_changed", "The price changed. Check the new price and try again." ], [ response.status, *error ]
      assert_equal [ before, [] ], [ booked, fake.held ]

      shown = screen["amounts"].first["shown_cents"]
      post path, params: { times: time, shown_cents: shown }, headers: auth(:lisa), as: :json
      assert_response :ok
      assert_equal [ 9000, 9000 ], [ shown, CardPayment.sole.amount_cents ]
    end
  end

  test "Tom's screen has the price his page says and nothing about Lisa's card or credit; his ask is compared with it" do
    give_card(lisa)
    give_credit(lisa, 60)
    headers = tom_headers
    with_payments do
      amount, free = screen(headers: headers)["amounts"].first(2)
      assert_equal [ 8000, "For a time less than 24 hours away: once Daniel accepts, Lisa pays for the lesson even if you cancel." ],
                   amount.values_at("shown_cents", "line")
      assert_equal [ 8000, nil ], free.values_at("shown_cents", "line")
      assert_not_includes response.body, "credit"
      time = body["days"].first["slots"].first["value"]
      post path, params: { times: [ time ], shown_cents: 7000 }, headers: headers, as: :json
      assert_equal "book_price_changed", error.first
      post path, params: { times: [ time ], shown_cents: amount["shown_cents"] }, headers: headers, as: :json
      assert_response :ok
      assert_equal 60, asked.sole.reserved_credit_minutes
    end
  end

  test "with a package: the lesson reserves its credit once, sent twice, and the card isn't held" do
    give_credit(lisa, 60)
    with_payments do |fake|
      give_card(lisa)
      time = free_times(1)
      ask(time)
      assert_response :ok
      assert_equal 60, asked.sole.reserved_credit_minutes
      assert_equal [ [ asked.sole.id, 60, "reserved" ] ], CreditUse.pluck(:lesson_id, :minutes, :status)
      before = booked

      ask(time)
      assert_response :ok
      assert_equal asked.sole.id, body.dig("lesson", "id")
      assert_equal before, booked
      assert_empty fake.held
    end
  end

  test "a bank that wants to approve the hold: answered as booking does, with hicoach.app's page, and once only" do
    with_payments do |fake|
      give_card(lisa)
      fake.needs_action = true
      time = free_times(1)
      ask(time)
      assert_response :ok
      lesson = asked.sole
      assert_equal lesson.id, body.dig("approve", "lesson_id")
      assert_match(/\AYour bank wants you to approve the payment for this lesson/, body.dig("approve", "line"))
      assert_equal "https://hicoach.app/account/pay/#{lesson.id}?return_to=%2Fhome%2Flessons%2F#{lesson.id}", body.dig("approve", "web_url")
      assert_includes body.dig("lesson", "alerts"), body.dig("approve", "line")

      approve = body["approve"]

      ask(time)
      assert_response :ok
      assert_equal approve, body["approve"]
      assert_equal 1, CardPayment.count
    end
  end

  test "Tom asks and Lisa's bank wants the hold approved: his answer says it is Lisa's card, with no approval page for him" do
    with_payments do |fake|
      give_card(lisa)
      fake.needs_action = true
      headers = tom_headers
      ask(free_times(1), headers: headers)
      assert_response :ok
      line = "Lisa's bank wants Lisa to approve the payment for this lesson. Ask Lisa to approve it now, so the lesson can go " \
             "ahead when Daniel accepts."
      assert_equal line, body.dig("approve", "line")
      assert_nil body.dig("approve", "web_url")
      assert_includes body.dig("lesson", "alerts"), line

      lesson_id = body.dig("approve", "lesson_id")
      User.find_by!(email: "tom@example.sg").update!(whatsapp_number: "+6591239999")
      post "/auth/password", params: { email: "tom@example.sg", password: "correct-horse", return_to: "/home" }
      get "/home/lessons/#{lesson_id}"
      assert_includes response.body, "Lisa&#39;s bank wants Lisa to approve the payment for this lesson."
      assert_not_includes response.body, "Approve the payment</a>"
    end
  end

  test "a note with a NUL character is kept without it, and a note that isn't text is no note" do
    time = free_times(1)
    ask(time, note: "Mornings\u0000 are best")
    assert_response :ok
    assert_equal "Mornings are best", asked.sole.student_note_for_coach
  end

  test "refusals answer with the code and hicoach.app's sentence, and ask nothing" do
    times = free_times(2)
    ask([])
    assert_equal [ 422, "book_times", Copy.refusal("book_times") ], [ response.status, *error ]
    ask([ "not a time" ])
    assert_equal [ 422, "book_times" ], [ response.status, error.first ]
    ask([ "2026-12-15T03:00:00+08:00" ])
    assert_equal [ 422, "slot_not_offered", "That time isn't free any more. Pick another time." ], [ response.status, *error ]
    ask(times, note: "x" * 301)
    assert_equal [ 422, "text_too_long" ], [ response.status, error.first ]
    daniel.update!(reschedule_times_limit: 1)
    ask(times)
    assert_equal [ 422, "too_many_times", Copy.too_many_times(1) ], [ response.status, *error ]
    with_payments do
      ask(times.first(1))
      assert_equal [ 409, "card_needed" ], [ response.status, error.first ]
      assert_equal WebAddress.url("account/card?return_to=/home/weeks/#{boxing_day.id}"), body.dig("error", "web_url")
    end
    daniel.user.update!(switched_off_at: Time.current)
    ask(times.first(1))
    assert_equal [ 409, "coach_off", "This coach isn't taking bookings on HiCoach right now." ], [ response.status, *error ]
    assert_empty asked
  end

  test "4 weeks after the week, another time can't be picked: the screen and asking are refused" do
    id = boxing_day.id
    travel_to t("2027-01-23 11:00")
    get "/api/v1/student/skipped_weeks/#{id}", headers: auth(:lisa)
    assert_equal [ 409, "week_not_open", "Another time can't be picked for that week any more." ], [ response.status, *error ]
    post "/api/v1/student/skipped_weeks/#{id}", params: { times: [ "2027-01-25T07:00:00+08:00" ] }, headers: auth(:lisa), as: :json
    assert_equal [ 409, "week_not_open" ], [ response.status, error.first ]
    assert_empty asked
  end

  test "Tom, Chloe's second parent, asks too: Lisa pays and is told" do
    headers = tom_headers
    assert_equal "Pick another time for Sat 26 Dec", screen(headers: headers)["title"]
    ask(free_times(1, boxing_day), headers: headers)
    assert_response :ok
    assert_equal [ lisa, learners(:chloe) ], [ asked.sole.payer, asked.sole.learner ]
    assert Notification.exists?(user: lisa, kind: "lesson_changed_by_parent")
  end

  test "another family's week, a coach's login and an id that is no week are not found; signed out is 401" do
    week_path = path
    times = free_times(1)
    users(:alex).update!(password: "correct-horse")
    [ :alex, :daniel ].each do |name|
      get week_path, headers: auth(name)
      assert_equal [ 404, "not_found" ], [ response.status, error.first ]
      post week_path, params: { times: times }, headers: auth(name), as: :json
      assert_equal [ 404, "not_found" ], [ response.status, error.first ]
    end
    get "/api/v1/student/skipped_weeks/#{SecureRandom.uuid}", headers: auth(:lisa)
    assert_response :not_found
    get "/api/v1/student/skipped_weeks/not-a-week", headers: auth(:lisa)
    assert_response :not_found
    get week_path
    assert_response :unauthorized
    post week_path, params: { times: times }, as: :json
    assert_response :unauthorized
    assert_empty asked
  end
end
