require "test_helper"

# Booking in the app (piece A6): hicoach.app's booking page as JSON, under /api/v1/student/coaches/:slug/booking.
# Sat 12 Dec 2026, 8:45 am: Daniel teaches tennis at S$80 an hour; his Sun 13 Dec 9:00 am and Wed 16 Dec
# 7:00 am are free, Alex has Sun 13 Dec 10:00 am. Lisa pays for her daughter Chloe's lessons with him.
class StudentBookingApiTest < ActionDispatch::IntegrationTest
  include ExampleMatching

  BOOKING = "/api/v1/student/coaches/daniel-reyes/booking".freeze
  SUNDAY = "2026-12-13T09:00:00+08:00".freeze
  WEDNESDAY = "2026-12-16T07:00:00+08:00".freeze
  FREE = "Free to cancel until 24 hours before.".freeze

  setup do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
  end

  def daniel = coach_profiles(:daniel)
  def lisa = users(:lisa)

  def ask(path = "", params: {}, user: :lisa)
    get "#{BOOKING}#{path}", params: params, headers: auth(user)
    response.parsed_body
  end

  def send_it(params = {}, headers: auth(:lisa), **more)
    post BOOKING, params: params.merge(more), headers: headers, as: :json
    response.parsed_body
  end

  def assert_refused(status, code)
    assert_response status
    assert_equal code, response.parsed_body.dig("error", "code")
    assert response.parsed_body.dig("error", "message").present?
  end

  def tom_headers
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse")
    ParentLinks.accept(ParentLinks.create(lisa, learners(:chloe), now: Time.current), tom, now: Time.current)
    post "/api/v1/sessions", params: { email: tom.email, password: "correct-horse" }, as: :json
    bearer(response.parsed_body.fetch("token"))
  end

  # A 2-hour tennis package of Daniel's at S$160 that Lisa has 1 h left of, set to renew.
  def small_package_with_an_hour_left
    package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 2, price_cents: 16_000)
    Packages::Buy.new(PackageLink.create!(coach_profile: daniel, package: package), lisa, now: Time.current, auto_renew: true).call
    package.package_purchases.sole.credit_batch.update!(minutes: 60)
  end

  def weekly_class_from(starts_at)
    form = { starts_at: starts_at, duration_minutes: 60, repeats: true, location_name: "Kallang Tennis Centre", capacity: 2,
             min_students: 2, title: "Beginners' clinic", rates: [ { students: 2, hourly_rate_cents: 6000 } ] }
    GroupClasses::Create.new(daniel, ActionController::Parameters.new(form), now: Time.current).call
  end

  test "wanted times bring suggested starts the screen has on their days too; the declined lesson's screen opens it" do
    assert_nil ask["suggested"]
    screen = ask(params: { length: 60, wanted: [ SUNDAY, WEDNESDAY ] })
    starts = screen["days"].flat_map { _1["parts"] }.flat_map { _1["starts"] }
    assert_equal "Suggested", screen.dig("suggested", "label")
    assert screen.dig("suggested", "starts").any?
    screen.dig("suggested", "starts").each do |start|
      assert_equal start.except("label"), starts.find { _1["starts_at"] == start["starts_at"] }.except("label")
      assert start["free"]
      assert_match(/\A\w{3} \d+ \w{3}, /, start["label"])
      assert_not_includes [ SUNDAY, WEDNESDAY ], start["starts_at"]
    end

    asked = create_request(learner: :chloe, payer: lisa, starts_at: t("2026-12-16 07:00"), ends_at: t("2026-12-16 08:00"))
    get "/api/v1/student/lessons/#{asked.id}", headers: auth(:lisa)
    assert_nil response.parsed_body["other_times"]
    asked.update!(status: "declined")
    get "/api/v1/student/lessons/#{asked.id}", headers: auth(:lisa)
    assert_equal({ "label" => "Pick another time", "address" => "/my/coaches/daniel-reyes/book?length=60&wanted=2026-12-16T07%3A00%3A00%2B08%3A00" },
                 response.parsed_body["other_times"])
    CoachSport.where(coach_profile: daniel).delete_all
    get "/api/v1/student/lessons/#{asked.id}", headers: auth(:lisa)
    assert_nil response.parsed_body["other_times"], "the coach takes no bookings"
  end

  # Daniel answers a message from Priya 50 minutes after noon on each of the days.
  def answer_messages(days)
    chat = Conversation.find_or_create_by!(coach_profile: daniel, person: users(:priya))
    days.each do |day|
      Chat::Post.new(chat, sender: users(:priya), as: "student", text: "Hello", now: t("#{day} 12:00")).call
      Chat::Post.new(chat, sender: users(:daniel), as: "coach", text: "Hi", now: t("#{day} 12:50")).call
    end
  end

  test "the booking screen: the coach, the lengths with their price, the days and starts, and the form's words" do
    key = "coaches/#{daniel.id}/video/rally.mp4"
    daniel.update!(verified_at: t("2026-12-01 10:00"), id_checked_at: t("2026-12-01 10:00"), tags: %w[kid_friendly balls_provided], video_key: key,
                   bio: "Junior squads since 2012.\nI play on clay.")
    Review.create!(coach_profile: daniel, author: users(:priya), stars: 5, words: "Patient with Chloe.")
    PromoCode.create!(code: "SUMMER10", coach_profile: daniel, percent_off: 50, weekly_weeks: 1)
    answer_messages(%w[2026-12-07 2026-12-08 2026-12-09 2026-12-10 2026-12-11])
    screen = ask
    assert_response :ok
    assert_matches_example "student_booking.json", screen
    assert_equal [ "Daniel Reyes", [ "Tennis · S$80 an hour" ], "open", nil ], [ screen.dig("coach", "name"), screen["price_lines"], screen["state"], screen["state_line"] ]
    # Slice 11, piece 3: the video through a signed link that runs out (Coach::Media::READ_LINK), the badge
    # with its words and line, and the tags in CoachProfile::TAGS order.
    assert_equal [ "https://storage.example.test/#{key}?expires_in=21600", "Watch Daniel's video", true,
                   { "label" => "Verified Coach", "spoken" => "Verified coach", "line" => "HiCoach has checked this coach's ID and coaching certificate.", "seal" => true },
                   [ "Balls provided", "Kid-friendly" ] ],
                 screen["coach"].values_at("video_url", "video_label", "verified", "badge", "tags")
    assert_equal [ "About Daniel", "Junior squads since 2012.\nI play on clay." ], screen["coach"].values_at("about_heading", "about")
    assert_equal [ [ 30, "30 min", false ], [ 60, "1 h", true ], [ 90, "1 h 30 min", false ], [ 120, "2 h", false ] ],
                 screen["lengths"].map { _1.values_at("minutes", "label", "current") }
    assert_equal [ "1 h, S$80" ], screen["length_price_lines"]
    assert screen["days"].all? { _1["free"] }, "a day with no free time is left out"
    assert_not_includes screen["days"].map { _1["label"] }, "Fri 25 Dec"
    sunday = screen["days"].find { _1["date"] == "2026-12-13" }
    starts = sunday["parts"].flat_map { _1["starts"] }
    nine = starts.find { _1["starts_at"] == SUNDAY }
    assert_equal [ true, "Sun 13 Dec, 9:00 to 10:00 am", "2026-12-13T10:00:00+08:00" ], nine.values_at("free", "span", "ends_at")
    assert_equal "Daniel isn't free 8:00 to 9:00 am.", starts.find { _1["starts_at"] == "2026-12-13T08:00:00+08:00" }["taken_line"], "Priya's lesson"
    assert_equal [ [ learners(:chloe).id, "Chloe" ], [ "", "Me" ], [ "new", "A new child" ] ], screen["people"].map { _1.values_at("id", "name") }
    assert_equal [ "Set a custom time", "Repeat every week", FREE, "Book now", 12, 300 ],
                 [ screen["custom_label"], screen["repeat_label"], screen["money_line"], screen["button"], screen["max_times"], screen.dig("note", "max") ]
    assert_equal({ "place" => "Place", "court" => "Court booking", "note" => "Title and note" }, screen["rows"])

    longer = ask(params: { length: 90 })
    assert_equal [ "1 h 30 min, S$120" ], longer["length_price_lines"]
    assert_equal "Daniel isn't free 6:00 to 7:30 pm.",
                 longer["days"].find { _1["date"] == "2026-12-14" }["parts"].flat_map { _1["starts"] }.find { _1["starts_at"] == "2026-12-14T18:00:00+08:00" }["taken_line"]
  end

  test "the screen has the credit left with the coach, in the words of hicoach.app's booking page" do
    assert_equal [], ask["credit_lines"]
    give_credit(lisa, 90, expires_on: Date.new(2027, 10, 1))
    assert_equal [ "1 h 30 min of credit until 1 Oct 2027" ], ask["credit_lines"]
  end

  test "the coach's classes anyone can join, one to show and the rest behind a line; not one hidden from the login" do
    classes = (1..5).map do |n|
      GroupClasses::Create.new(daniel, ActionController::Parameters.new(
        starts_at: "2026-12-#{13 + n}T15:00:00+08:00", duration_minutes: 90, location_name: "Kallang Tennis Centre", capacity: 2,
        rates: [ { students: 1, hourly_rate_cents: 6000 }, { students: 2, hourly_rate_cents: 4000 } ], title: "Clinic #{n}", listed: n < 5
      ), now: Time.current).call
    end
    screen = ask
    assert_equal [ "Group classes", [ "Clinic 1", "Clinic 2", "Clinic 3", "Clinic 4" ], 1, "Show 3 more classes" ],
                 [ screen["classes_heading"], screen["classes"].map { _1["title"] }, *screen.values_at("classes_shown", "more_classes_label") ]
    assert_equal [ "Mon 14 Dec, 3:00 pm · 1 h 30 min", "2 of 2 places left", "https://hicoach.app/g/#{classes.first.display_code}" ],
                 screen["classes"].first.values_at("when_line", "places_line", "web_url")

    GuardianLink.find_or_create_by!(parent: lisa, learner: learners(:chloe))
    GroupClassHiding.create!(group_class: classes.first, learner: learners(:chloe))
    screen = ask
    assert_equal [ [ "Clinic 2", "Clinic 3", "Clinic 4" ], "Show 2 more classes" ], [ screen["classes"].map { _1["title"] }, screen["more_classes_label"] ]
  end

  # Slice 11, piece 5: what the app's booking screen shows from piece 6.
  test "the rating, the newest 5 reviews that show as others see them, and how many show in all" do
    reviews = (1..7).map do |n|
      author = User.create!(name: "Ana#{n} Tan", email: "ana#{n}@example.sg", roles: [])
      Review.create!(coach_profile: daniel, author: author, stars: n == 7 ? 1 : 4, words: ("Clear drills." if n == 1),
                     updated_at: Time.current - n.hours)
    end
    reviews.last.update!(hidden_at: Time.current, hidden_by: users(:marcus), hidden_reason: "Abuse")
    screen = ask
    assert_equal({ "line" => "4.0 (6 reviews)", "spoken" => "Rated 4.0 out of 5 from 6 reviews", "average" => "4.0", "count" => 6 }, screen["rating"])
    assert_equal 6, screen["all_reviews_count"]
    assert_equal [ "Reviews", "Show all reviews" ], screen.values_at("reviews_heading", "all_reviews_label")
    assert_equal reviews.first(5).map(&:id), screen["reviews"].map { _1["id"] }
    assert_equal({ "id" => reviews.first.id, "author" => "Ana1 T.", "stars" => 4, "stars_spoken" => "4 out of 5 stars",
                   "words" => "Clear drills.", "changed" => "Sat 12 Dec", "can_report" => true, "reported_line" => nil }, screen["reviews"].first)
    assert_nil screen["reviews"].second["words"]
  end

  test "with no reviews: No reviews yet, a null average and an empty list" do
    screen = ask
    assert_equal({ "line" => "No reviews yet", "spoken" => "No reviews yet", "average" => nil, "count" => 0 }, screen["rating"])
    assert_equal [ [], 0 ], screen.values_at("reviews", "all_reviews_count")
  end

  test "the button to message the coach, also while they take no bookings" do
    assert_equal "Message Daniel", ask["coach"]["message_label"]
    daniel.weekly_availabilities.delete_all
    screen = ask
    assert_equal [ "closed", "Message Daniel" ], [ screen["state"], screen["coach"]["message_label"] ]
  end

  def no_lessons_taught! = Lesson.where(coach_profile: daniel, ends_at: ..Time.current).update_all(status: "cancelled")

  test "how fast the coach replies, once they have 5 timed replies" do
    no_lessons_taught!
    answer_messages(%w[2026-12-07 2026-12-08 2026-12-09 2026-12-10])
    coach = ask["coach"]
    assert coach.key?("reply_line")
    assert_nil coach["reply_line"]
    answer_messages(%w[2026-12-11])
    assert_equal "Usually replies within 1 hour", ask["coach"]["reply_line"]
  end

  test "the lessons the coach has taught, from 10 up, before how fast they reply" do
    lesson = ->(day) { create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-11-#{day} 10:00"), ends_at: t("2026-11-#{day} 11:00"), status: "completed") }
    no_lessons_taught!
    (11..19).each(&lesson)
    assert_nil ask["coach"]["reply_line"]
    lesson.call(20)
    assert_equal "10 lessons taught", ask["coach"]["reply_line"]
    answer_messages(%w[2026-12-07 2026-12-08 2026-12-09 2026-12-10 2026-12-11])
    assert_equal "10 lessons taught · Usually replies within 1 hour", ask["coach"]["reply_line"]
  end

  test "a coach without a video, tags or the badge: the fields are there, empty" do
    coach = ask["coach"]
    assert_equal [ nil, nil, false, nil, [] ], coach.values_at("video_url", "video_label", "verified", "badge", "tags")
    assert_equal %w[badge tags verified video_label video_url], (coach.keys & %w[video_url video_label verified badge tags]).sort
    assert_equal [ [ "about_heading", nil ], [ "about", nil ] ], coach.slice("about_heading", "about").to_a
  end

  test "Lisa asks for a lesson for Chloe and sees it; the same request sent again is the same answer" do
    params = { times: [ SUNDAY ], learner_id: learners(:chloe).id, note: "Backhand" }
    body = send_it(params)
    assert_response :ok
    assert_matches_example "student_booking_sent.json", body
    lesson = Lesson.find_by!(payer: lisa, status: "waiting_for_coach")
    assert_equal [ "Daniel has your request. You'll be told when Daniel answers.", [ lesson.id ], [], lesson.id, nil ],
                 [ body["notice"], body["lesson_ids"], body["weekly_request_ids"], body.dig("lesson", "id"), body["approve"] ]
    assert_equal "Waiting for Daniel", body.dig("lesson", "status")

    again = send_it(params)
    assert_response :ok
    assert_equal body, again
    assert_equal 1, Lesson.where(payer: lisa, created_via: "student_booking").count
    assert_equal 1, Notification.where(kind: "booking_requested").count

    [ { note: "Forehand" }, { title: "Match play" } ].each do |other|
      send_it(params.merge(other))
      assert_refused :conflict, "book_asked_already"
    end
  end

  test "a note or place with a NUL character is kept without it, and a note that isn't text is no note" do
    send_it(times: [ SUNDAY ], learner_id: learners(:chloe).id, note: "Back\u0000hand", location_name: "Condo\u0000 court")
    assert_response :ok
    lesson = Lesson.find_by!(payer: lisa, status: "waiting_for_coach")
    assert_equal [ "Backhand", "Condo court" ], [ lesson.student_note_for_coach, lesson.location_name ]
    lesson.destroy!

    send_it(times: [ SUNDAY ], learner_id: learners(:chloe).id, note: { "a" => 1 })
    assert_response :ok
    assert_nil Lesson.find_by!(payer: lisa, status: "waiting_for_coach").student_note_for_coach
  end

  test "while payments are on, the same request sent twice holds the card once" do
    with_payments do |fake|
      give_card(lisa)
      2.times do
        body = send_it(times: [ SUNDAY, WEDNESDAY ])
        assert_response :ok
        assert_equal "Daniel has your 2 requests. You'll be told when Daniel answers.", body["notice"]
        assert_equal({ "title" => "2 bookings sent",
                       "line" => "Daniel has to accept before each lesson is confirmed. You'll be told when Daniel answers." }, body["sent"])
        assert_nil body["lesson"]
      end
      assert_equal 2, Lesson.where(payer: lisa, created_via: "student_booking").count
      assert_equal [ 8000, 8000 ], CardPayment.where(payer: lisa).pluck(:amount_cents)
      assert_equal 2, fake.held.size
    end
  end

  test "a bank that wants to approve the hold: the answer names the lesson, on hicoach.app for now, twice alike" do
    with_payments do |fake|
      give_card(lisa)
      fake.needs_action = true
      body = send_it(times: [ SUNDAY ])
      lesson = Lesson.find_by!(payer: lisa, created_via: "student_booking")
      assert_equal lesson.id, body.dig("approve", "lesson_id")
      assert_match(/\AYour bank wants you to approve the payment for this lesson/, body.dig("approve", "line"))
      assert_equal "https://hicoach.app/account/pay/#{lesson.id}?return_to=%2Fhome%2Flessons%2F#{lesson.id}", body.dig("approve", "web_url")
      assert_equal "https://hicoach.app/account/pay/#{lesson.id}?return_to=%2Fhome%2Flessons%2F#{lesson.id}", body.dig("approve", "web_url")
      assert_equal body["approve"], send_it(times: [ SUNDAY ])["approve"]
      assert_equal 1, CardPayment.where(payer: lisa).count
    end
  end

  test "Tom books for Chloe and his bank wants the hold approved: it is his own card, so the line is the payer's" do
    with_payments do |fake|
      headers = tom_headers
      tom = User.find_by!(email: "tom@example.sg")
      give_card(tom)
      fake.needs_action = true
      body = send_it({ times: [ SUNDAY ], learner_id: learners(:chloe).id }, headers: headers)
      lesson = Lesson.find_by!(payer: tom, created_via: "student_booking")
      assert_equal lesson.id, body.dig("approve", "lesson_id")
      assert_match(/\AYour bank wants you to approve the payment for this lesson/, body.dig("approve", "line"))
      assert_equal "https://hicoach.app/account/pay/#{lesson.id}?return_to=%2Fhome%2Flessons%2F#{lesson.id}", body.dig("approve", "web_url")
    end
  end

  test "a weekly request sent twice is one weekly request" do
    2.times do
      body = send_it(times: [ WEDNESDAY ], repeat: true)
      assert_response :ok
      assert_equal "Daniel has your weekly request. You'll be told when Daniel answers.", body["notice"]
      assert_equal [ [], 1 ], [ body["lesson_ids"], body["weekly_request_ids"].size ]
    end
    assert_equal 1, RecurringSeries.where(payer: lisa, status: "waiting_for_coach").count
  end

  GOOGLE_OFFER = { "google" => true, "title" => "Add your lessons to Google Calendar",
                   "line" => "Your lessons show in your calendar, and times you're busy are marked when you book.",
                   "button_label" => "Connect Google Calendar" }.freeze
  IPHONE_OFFER = { "title" => "Add your lessons to your calendar",
                   "line" => "Your lessons show in your calendar, and times you're busy are marked when you book.",
                   "button_label" => "Choose a calendar" }.freeze

  test "a first booking with nothing connected carries the calendar card: Google's words while Google is on" do
    headers = tom_headers
    with_google_calendar do
      body = send_it({ times: [ SUNDAY ] }, headers: headers)
      assert_matches_example "student_booking_sent_first.json", body
      assert_equal GOOGLE_OFFER.merge("iphone" => IPHONE_OFFER), body["calendar_offer"]
    end
  end

  test "with Google off, the first booking's card has the iPhone's words only" do
    body = send_it({ times: [ SUNDAY ] }, headers: tom_headers)
    assert_equal({ "google" => false, "title" => nil, "line" => nil, "button_label" => nil, "iphone" => IPHONE_OFFER },
                 body["calendar_offer"])
  end

  test "a second booking has no calendar card" do
    headers = tom_headers
    with_google_calendar do
      assert send_it({ times: [ SUNDAY ] }, headers: headers)["calendar_offer"]
      assert_nil send_it({ times: [ WEDNESDAY ] }, headers: headers)["calendar_offer"]
    end
  end

  test "asking again for the same first booking gives the same card" do
    headers = tom_headers
    with_google_calendar do
      first = send_it({ times: [ SUNDAY ] }, headers: headers)
      assert_equal first, send_it({ times: [ SUNDAY ] }, headers: headers)
    end
  end

  test "a first booking that is weekly counts like one lesson" do
    with_google_calendar do
      assert_equal true, send_it({ times: [ WEDNESDAY ], repeat: true }, headers: tom_headers).dig("calendar_offer", "google")
    end
  end

  test "no calendar card for someone with Google connected" do
    headers = tom_headers
    CalendarConnection.create!(user: User.find_by!(email: "tom@example.sg"), provider: "google", google_account: "tom.lee@gmail.example")
    with_google_calendar { assert_nil send_it({ times: [ SUNDAY ] }, headers: headers)["calendar_offer"] }
  end

  test "no calendar card for someone with Apple Calendar on, on an iPhone" do
    headers = tom_headers
    tom = User.find_by!(email: "tom@example.sg")
    jwt = AllowlistedJwt.create!(user: tom, jti: SecureRandom.uuid, exp: 30.days.from_now)
    CalendarConnection.create!(user: tom, provider: "iphone", phone_id: "phone-1", allowlisted_jwt: jwt)
    with_google_calendar { assert_nil send_it({ times: [ SUNDAY ] }, headers: headers)["calendar_offer"] }
  end

  test "a login HiCoach stopped from booking gets HiCoach's WhatsApp chat" do
    BookingStop.stub(:stopped?, true) do
      assert_equal [ "stopped", Copy.refusal("account_stopped"), "Message HiCoach", "https://wa.me/6597375966" ],
                   ask.values_at("state", "state_line", "web_label", "web_url")
    end
  end

  test "with no card, Lisa sees the times and the details; sending the request leads to hicoach.app's card page" do
    with_payments do
      screen = ask
      assert_equal [ "open", nil, nil, nil, "You add a card next. Nothing is taken when you add your card." ],
                   screen.values_at("state", "state_line", "web_label", "web_url", "card_line")

      send_it(times: [ SUNDAY ])
      assert_refused :conflict, "card_needed"
      assert_equal "https://hicoach.app/account/card?return_to=/daniel-reyes", response.parsed_body.dig("error", "web_url")
      assert_equal({ "steps" => [ "Pick a time", "Add a card", "Book" ], "line" => "Add a card and your booking goes to Daniel.",
                     "none_line" => "Lessons are paid by card. Add yours once and it is used for every lesson you book.", "times" => [ "Sun 13 Dec, 9:00 to 10:00 am" ],
                     "money_line" => "Daniel has to accept first. S$80 is held on your card, not taken. Free to cancel until 24 hours before.", "shown_cents" => 8000 },
                   response.parsed_body.dig("error", "asking"))
      assert_equal [ "Pick a time", "Add a card", "Book" ], screen["steps"]
      give_card(lisa)
      assert_equal [ nil, [ "Pick a time", "Book" ] ], ask.values_at("card_line", "steps")
      lisa.payment_cards.delete_all
      ask("/details", params: { times: [ SUNDAY ] })
      assert_response :ok
      assert_empty Lesson.where(payer: lisa, created_via: "student_booking")
    end
  end

  # M159: Lisa has 1 h of credit with Daniel and no card.
  test "with credit and no card, the details ask for a card only when the request costs more than the credit" do
    CreditBatch.create!(payer: lisa, coach_profile: daniel, sport: sports(:tennis), source: "moved", minutes: 60,
                        added_at: 3.weeks.ago, expires_on: Date.new(2027, 12, 22))
    line = "You add a card next. Nothing is taken when you add your card."
    with_payments do
      card = ->(json) { json.values_at("card_line", "steps") }
      assert_equal [ nil, [ "Pick a time", "Book" ] ], card.(ask)
      assert_equal [ nil, [ "Pick a time", "Book" ] ], card.(ask("/details", params: { times: [ SUNDAY ] }))
      two = { times: [ SUNDAY, WEDNESDAY ] }
      assert_equal [ line, [ "Pick a time", "Add a card", "Book" ] ], card.(ask("/details", params: two))
      assert_equal line, ask("/details", params: { times: [ SUNDAY ], repeat: true })["card_line"]

      send_it(two)
      assert_refused :conflict, "card_needed"
      assert_equal [ "Pick a time", "Add a card", "Book" ], response.parsed_body.dig("error", "asking", "steps")
      sent = send_it(times: [ SUNDAY ], shown_cents: 0)
      assert_response :ok
      assert_equal 60, Lesson.find(sent["lesson_ids"].sole).reserved_credit_minutes
    end
  end

  test "with no card but credit, the card step says the credit pays first" do
    give_credit(lisa, 60)
    with_payments do
      send_it(times: [ SUNDAY, WEDNESDAY ])
      assert_refused :conflict, "card_needed"
      asking = response.parsed_body.dig("error", "asking")
      assert_match(/\ADaniel has to accept first\. 1 h of your credit is used\./, asking["money_line"])
      assert_equal "Lessons are paid by card, after any credit you have with Daniel. Add yours once and it is used for every lesson you book.",
                   asking["none_line"]

      # Credit doesn't pay for a class.
      CoachSport.where(coach_profile: daniel).update_all(class_rates: { "2" => 6000, "3" => 5000 })
      send_it(times: [ SUNDAY ], class_size: "3", location_name: "Kallang Tennis Centre")
      assert_refused :conflict, "card_needed"
      assert_equal "Lessons are paid by card. Add yours once and it is used for every lesson you book.", response.parsed_body.dig("error", "asking", "none_line")
    end
  end

  test "a declined card books nothing and gives the card page to change it" do
    give_card(lisa)
    with_payments do |fake|
      fake.decline_with = "card_declined"
      send_it(times: [ SUNDAY ])
      assert_refused :conflict, "card_declined"
      assert_equal "https://hicoach.app/account/card?return_to=/daniel-reyes", response.parsed_body.dig("error", "web_url")
      assert_empty Lesson.where(payer: lisa, created_via: "student_booking")
    end
  end

  test "who may book: signed in, not on their own page, for their own children; Tom books for Chloe too" do
    get BOOKING
    assert_refused :unauthorized, "unauthorized"
    ask(user: :daniel)
    assert_refused :not_found, "not_found"
    get "/api/v1/student/coaches/nobody-here/booking", headers: auth(:lisa)
    assert_refused :not_found, "not_found"
    assert_equal "That coach's page isn't open.", response.parsed_body.dig("error", "message")

    stranger = Children.add(users(:alex), name: "Max Tan", birth_year: 2016, now: Time.current)
    send_it(times: [ SUNDAY ], learner_id: stranger.id)
    assert_refused :unprocessable_entity, "book_who"

    body = send_it({ times: [ SUNDAY ], learner_id: learners(:chloe).id }, headers: tom_headers)
    assert_response :ok
    assert_equal [ learners(:chloe), "Tom Lee" ], Lesson.find(body["lesson_ids"].sole).then { [ _1.learner, _1.payer.name ] }
  end

  test "the custom time: the lists, and whether Daniel is free then with the span and the price" do
    custom = ask("/custom", params: { day: "2026-12-16", starts: "07:00", minutes: "75" })
    assert_response :ok
    assert_matches_example "student_booking_custom.json", custom
    assert_equal [ "free", true, "Daniel has nothing on then.", "Wed 16 Dec, 7:00 to 8:15 am", [ "1 h 15 min, S$100" ] ],
                 custom.values_at("answer", "free", "said_line", "span", "price_lines")
    assert_equal({ "day" => "2026-12-16", "starts" => "07:00", "minutes" => "75" }, custom["time"])

    taken = ask("/custom", params: { day: "2026-12-13", starts: "09:30", minutes: "60" })
    assert_equal [ "taken", false, "Daniel isn't free 9:30 to 10:30 am." ], taken.values_at("answer", "free", "said_line")
    assert_equal "too_soon", ask("/custom", params: { day: "2026-12-12", starts: "08:00", minutes: "60" })["answer"]

    body = send_it(day: "2026-12-16", starts: "07:00", minutes: "75")
    assert_response :ok
    assert_equal [ t("2026-12-16 07:00"), 75 ], Lesson.find(body["lesson_ids"].sole).then { [ _1.starts_at, _1.duration_minutes ] }

    daniel.update!(custom_times: false)
    ask("/custom")
    assert_refused :conflict, "book_custom_off"
    assert_nil ask["custom_label"]
  end

  test "a group class asked for: the place's hint says it needs one, and the weekly question says class" do
    CoachSport.where(coach_profile: daniel).update_all(class_rates: { "2" => 6000, "3" => 5000 })
    assert_equal "A group class needs a place, so your friends know where to go.", ask.dig("place", "class_hint")

    assert_nil ask["weather_line"]
    assert_nil ask("/details", params: { times: [ WEDNESDAY ] }).fetch("weather_line")
    daniel.update!(weather_step_minutes: WeatherReport::WHOLE_LESSON)
    assert_equal "If weather stops a lesson once it has started, the whole lesson counts as played, so no credit comes back.", ask["weather_line"]
    assert_equal "If weather stops a lesson once it has started, the whole lesson counts as played, so no credit comes back.", ask("/details", params: { times: [ WEDNESDAY ] })["weather_line"]

    details = ask("/details", params: { times: [ WEDNESDAY ], class_size: "3" })
    assert_equal "If weather stops a class once it has started, the whole class counts as played, so the price stays the same.", details["weather_line"]
    assert_equal({ "question" => "Make this a weekly class?",
                   "lines" => [ "Every Wednesday, 7:00 to 8:00 am, with Daniel.", "Each class is free to cancel until 24 hours before." ],
                   "yes_label" => "Repeat every week", "no_label" => "Just this class", "shown_cents" => 8000, "first_time" => false }, details["weekly"])
  end

  test "a time already asked for can't be picked again, and says where the request is" do
    send_it(times: [ WEDNESDAY ])
    start = ask["days"].flat_map { _1["parts"] }.flat_map { _1["starts"] }.find { _1["starts_at"] == WEDNESDAY }
    assert_equal [ false, "You've already asked for that time. It is on Home, under \"Waiting for your coach\"." ], start.values_at("free", "taken_line")
  end

  test "the weekly question says when it is the first booking with this coach, until a request waits for the coach" do
    ben = User.create!(email: "ben@example.sg", name: "Ben Lim", roles: %w[student], password: "correct-horse")
    post "/api/v1/sessions", params: { email: ben.email, password: "correct-horse" }, as: :json
    headers = bearer(response.parsed_body.fetch("token"))
    first_time = lambda do
      get "#{BOOKING}/details", params: { times: [ WEDNESDAY ] }, headers: headers
      response.parsed_body.dig("weekly", "first_time")
    end
    assert_equal true, first_time.call
    send_it({ times: [ SUNDAY ] }, headers: headers)
    assert_response :ok
    assert_equal false, first_time.call
  end

  test "no weekly question for the week another weekly lesson left free, and Repeat every week says why it can't" do
    assert_equal "Make this a weekly lesson?", ask("/details", params: { times: [ WEDNESDAY ] }).dig("weekly", "question")

    RecurringSeries.create!(coach_profile: daniel, sport: sports(:tennis), learner: learners(:marcus), payer: users(:marcus), status: "active",
                            weekday: 3, start_minute: 420, duration_minutes: 60, starts_on: Date.new(2026, 12, 9), rate_cents: 8000,
                            lessons_created_until: Date.new(2026, 12, 16))
    details = ask("/details", params: { times: [ WEDNESDAY ] })
    assert_nil details.fetch("weekly")
    assert_equal "Wed 16 Dec, 7:00 am", details["title"], "it can still be booked once"

    answer = send_it(times: [ WEDNESDAY ], repeat: true)
    assert_refused :conflict, "book_weekly_taken"
    assert_equal "This coach already has a weekly lesson or class on Wednesdays at 7:00 am, so yours can't repeat every week. " \
                 "Turn off \"Repeat every week\" to book it once, or pick another time.", answer.dig("error", "message")
  end

  test "the details step: the money line, the heading, and the weekly question while Repeat every week is off" do
    with_payments do
      give_card(lisa)
      details = ask("/details", params: { times: [ WEDNESDAY ] })
      assert_response :ok
      assert_matches_example "student_booking_details.json", details
      assert_equal [ "Daniel has to accept first. S$80 is held on your card, not taken. #{FREE}", "Wed 16 Dec, 7:00 am", "1 h of tennis with Daniel, S$80" ],
                   details.values_at("money_line", "title", "line")
      assert_equal({ "question" => "Make this a weekly lesson?",
                     "lines" => [ "Every Wednesday, 7:00 to 8:00 am, with Daniel, at S$80 a lesson.", "Each lesson is free to cancel until 24 hours before." ],
                     "yes_label" => "Repeat every week", "no_label" => "Just this lesson", "shown_cents" => 8000, "first_time" => false }, details["weekly"])

      two = ask("/details", params: { times: [ SUNDAY, WEDNESDAY ], length: 30 })
      assert_equal [ "Daniel has to accept first. S$80 is held on your card, not taken. #{FREE}", "2 lessons", "30 min of tennis with Daniel, S$40 each" ],
                   two.values_at("money_line", "title", "line")
      assert_equal "Make these weekly lessons?", two.dig("weekly", "question")

      # Two Wednesdays at one time would be one weekly lesson.
      same = ask("/details", params: { times: [ WEDNESDAY, "2026-12-23T07:00:00+08:00" ] })
      assert_equal [ "2 lessons", "Make this a weekly lesson?", details.dig("weekly", "lines"), "Just these lessons" ],
                   [ same["title"], *same["weekly"].values_at("question", "lines", "no_label") ]

      later = ask("/details", params: { times: [ "2026-12-23T07:00:00+08:00" ] })
      assert_equal "Daniel has to accept first. S$80 is paid by card. #{FREE}", later["money_line"], "held 6 days before it"

      weekly = ask("/details", params: { times: [ WEDNESDAY ], repeat: true })
      assert_equal [ "Daniel has to accept first. #{FREE}", nil ], weekly.values_at("money_line", "weekly")
      assert_nil ask("/details", params: { day: "2026-12-16", starts: "07:00", minutes: "75" })["weekly"], "a custom time is never weekly"

      # Tonight is less than 24 hours away.
      late = "lesson is less than 24 hours away: once Daniel accepts, you pay for it even if you cancel."
      tonight = ask("/details", params: { times: [ "2026-12-12T17:00:00+08:00" ] })
      assert_equal "S$80 is held on your card, not taken. This #{late}", tonight["money_line"]
      assert_equal "The first #{late} Later ones are free to cancel until 24 hours before.", tonight.dig("weekly", "lines").last

      nothing = ask("/details")
      assert_equal [ "The price of a lesson in the next 6 days is held on your card, not taken. #{FREE}", nil, nil ],
                   nothing.values_at("money_line", "title", "weekly")
    end
  end

  test "with credit for the first lesson, a weekly one names the price only as what the card pays after it" do
    credit = give_credit(lisa, 60)
    on_credit = "Paid with your credit, and by card if the credit runs out: S$80 a lesson."
    free = "Each lesson is free to cancel until 24 hours before."
    with_payments do
      give_card(lisa)
      question = ->(**asked) { ask("/details", params: { times: [ WEDNESDAY ], **asked }).dig("weekly", "lines") }
      assert_equal [ "Every Wednesday, 7:00 to 8:00 am, with Daniel.", on_credit, free ], question.call
      assert_equal "Daniel has to accept first. #{on_credit} #{FREE}", ask("/details", params: { times: [ WEDNESDAY ], repeat: true })["money_line"]
      assert_equal [ "Every Wednesday, 7:00 to 9:00 am, with Daniel, at S$160 a lesson.", free ], question.call(length: "120"), "an hour of two"
      credit.destroy!
      assert_equal [ "Every Wednesday, 7:00 to 8:00 am, with Daniel, at S$80 a lesson.", free ], question.call
    end
    give_credit(lisa, 60)
    assert_not_includes ask("/details", params: { times: [ WEDNESDAY ] }).dig("weekly", "lines").join, "by card", "payments off"
  end

  # Four weeks take credit as soon as the coach accepts, so a small package renews more than once that day: what the
  # student read before sending is what the card then pays.
  { "2 hours, 1 left" => [ 2, 60, [ 16_000 ] * 2, " Booking the first 4 weekly lessons renews it twice: 2 x S$160 is then taken from your card." ],
    "2 hours, 2 left" => [ 2, 120, [ 16_000 ] * 2, " Booking the first 4 weekly lessons renews it twice: 2 x S$160 is then taken from your card." ],
    "2 hours, 1 left, for 2-hour lessons" => [ 2, 60, [ 16_000 ] * 4, " Booking the first 4 weekly lessons renews it 4 times: 4 x S$160 is then taken from your card." ],
    "10 hours, 1 left" => [ 10, 60, [ 16_000 ], ": S$160 is then taken from your card." ],
    "10 hours, 9 left" => [ 10, 540, [], ": S$160 is then taken from your card." ]
  }.each do |name, (hours, left, taken, says)|
    test "the weekly question says how often the package renews, and the card pays that: #{name}" do
      with_payments do |airwallex|
        give_card(lisa)
        package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: hours, price_cents: 16_000)
        travel_to(t("2026-12-12 08:45")) do
          Packages::Buy.new(PackageLink.create!(coach_profile: daniel, package: package), lisa, now: Time.current, auto_renew: true).call
        end
        package.package_purchases.sole.credit_batch.update!(minutes: left)
        airwallex.captured.clear
        length = name.end_with?("2-hour lessons") ? "120" : "60"
        details = ask("/details", params: { times: [ WEDNESDAY ], length: length })
        assert_equal "Your package renews each time its credit is used up#{'.' unless says.start_with?(':')}#{says}", details.dig("weekly", "lines").find { _1.start_with?("Your package") }
        weekly = Requests::Book.new(lisa, daniel, times: [ WEDNESDAY ], length: length, repeat: true, learner_id: learners(:chloe).id, now: t("2026-12-12 08:45"))
        travel_to(t("2026-12-12 08:45")) do
          series = weekly.call.series.sole
          assert_empty airwallex.captured
          perform_enqueued_jobs(only: RenewPackageJob) { post "/api/v1/coach/series/#{series.id}/accept", headers: auth(:daniel) }
          assert_response :ok
        end
        assert_equal taken, airwallex.captured.map(&:last)
      end
    end
  end

  # The weeks that won't have a lesson aren't counted: 2-hour lessons on Wednesdays from 16 Dec, each renewing a
  # 2-hour package with 1 h left. The card is then asked for exactly what was said.
  { "a weekly class ends it after 2 weeks" => [ 2, ->(test) { test.weekly_class_from("2026-12-30T07:00:00+08:00") } ],
    "the coach is away one week" => [ 3, ->(test) { CoachHoliday.create!(coach_profile: test.daniel, starts_on: "2026-12-23", ends_on: "2026-12-23", set_at: Time.current) } ],
    "the child is away one week" => [ 3, ->(test) { StudentHoliday.create!(learner: test.learners(:chloe), set_by: test.lisa, starts_on: "2026-12-30", ends_on: "2026-12-30") } ],
    "a lesson has the time one week" => [ 3, ->(test) { test.create_request(learner: :alex, starts_at: test.t("2026-12-30 08:00"), ends_at: test.t("2026-12-30 09:00")).update!(status: "confirmed") } ],
    "its first lesson is weeks away" => [ 4, ->(_) { }, "2027-01-06T07:00:00+08:00" ]
  }.each do |name, (lessons, arrange, first)|
    test "the weekly question counts only the lessons that will be made: #{name}" do
      with_payments do |airwallex|
        first ||= WEDNESDAY
        give_card(lisa)
        small_package_with_an_hour_left
        arrange.call(self)
        airwallex.captured.clear
        times = lessons == 2 ? "twice" : "#{lessons} times"
        line = ask("/details", params: { times: [ first ], length: "120", learner_id: learners(:chloe).id }).dig("weekly", "lines").second
        assert_equal "Your package renews each time its credit is used up. Booking the first #{lessons} weekly lessons renews it #{times}: " \
                     "#{lessons} x S$160 is then taken from your card.", line
        assert_equal 0, RecurringSeries.where(payer: lisa, status: "waiting_for_coach").count, "nothing is saved"

        series = RecurringSeries.find(send_it(times: [ first ], length: 120, repeat: true, learner_id: learners(:chloe).id)["weekly_request_ids"].sole)
        perform_enqueued_jobs(only: RenewPackageJob) { post "/api/v1/coach/series/#{series.id}/accept", headers: auth(:daniel) }
        assert_response :ok
        # The daily job makes the ones more than 4 weeks ahead later.
        travel_to(Time.zone.iso8601(first) - 1.hour)
        perform_enqueued_jobs(only: RenewPackageJob) { Series::Extend.new(series.reload, now: Time.current).call }
        assert_equal lessons, series.lessons.count
        assert_equal [ 16_000 ] * lessons, airwallex.captured.map(&:last)
      end
    end
  end

  test "the same weekly time picked twice is counted once: the coach can accept only one" do
    with_payments do
      give_card(lisa)
      small_package_with_an_hour_left
      lines = ask("/details", params: { times: [ WEDNESDAY, "2026-12-23T07:00:00+08:00" ], length: "120" }).dig("weekly", "lines").join(" ")
      assert_includes lines, "Booking the first 4 weekly lessons renews it 4 times: 4 x S$160"
    end
  end

  # Another student's weekly lesson with Daniel, Thursdays 7:00 pm from February: he can't accept a weekly lesson then.
  def thursdays_from_february
    RecurringSeries.create!(coach_profile: daniel, sport: sports(:tennis), learner: learners(:alex), payer: users(:alex), weekday: 4,
                            start_minute: 19 * 60, duration_minutes: 60, starts_on: "2027-02-04", status: "active", rate_cents: 8000)
  end

  test "a weekly time the coach can't accept is left out of the count, and stops the request" do
    with_payments do
      give_card(lisa)
      small_package_with_an_hour_left
      thursdays_from_february
      both = [ WEDNESDAY, "2026-12-17T19:00:00+08:00" ]
      [ both, both.reverse ].each do |times|
        details = ask("/details", params: { times: times, length: "120", repeat: "true" })
        assert_includes details["money_line"], "Booking the first 4 weekly lessons renews it 4 times: 4 x S$160 is then taken from your card."
        assert_nil ask("/details", params: { times: times, length: "120" }).fetch("weekly")
      end

      answer = assert_no_difference("RecurringSeries.count") { send_it(times: both, length: 120, repeat: true) }
      assert_refused :conflict, "book_weekly_taken"
      assert_includes answer.dig("error", "message"), "on Thursdays at 7:00 pm"
      assert_equal 1, send_it(times: [ WEDNESDAY ], length: 120, repeat: true)["weekly_request_ids"].size
    end
  end

  test "the coach's weekly lessons are read once for the count, however many weekly times are asked for" do
    with_payments do
      give_card(lisa)
      small_package_with_an_hour_left
      thursdays_from_february
      reads = ->(times) do
        seen = 0
        count = ->(*, event) { seen += 1 if event[:sql].match?(/FROM "(recurring_series|series_periods|series_weeks)"/) }
        ActiveSupport::Notifications.subscribed(count, "sql.active_record") do
          assert_includes ask("/details", params: { times: times, length: "60" }).dig("weekly", "lines").join(" "), "renews"
        end
        seen
      end
      assert_equal reads.([ WEDNESDAY ]), reads.([ WEDNESDAY, "2026-12-16T08:00:00+08:00", "2026-12-21T07:00:00+08:00", "2026-12-21T08:00:00+08:00" ])
    end
  end

  test "a promo code: the details step says what it takes off, the request keeps it, and a wrong one is refused in words" do
    with_payments do
      give_card(lisa)
      code = PromoCode.create!(code: "SUMMER10", coach_profile: daniel, percent_off: 50, weekly_weeks: 1)

      details = ask("/details", params: { times: [ WEDNESDAY ], promo_code: "summer 10" })
      assert_equal [ "This lesson is S$40 (S$40 off with SUMMER10).", "Daniel has to accept first. S$40 is held on your card, not taken. #{FREE}" ], details.values_at("promo_line", "money_line")
      assert_equal [ "Every Wednesday, 7:00 to 8:00 am, with Daniel, at S$80 a lesson.",
                     "The first lesson is S$40 (S$40 off with SUMMER10). After that, S$80 a lesson.",
                     "Each lesson is free to cancel until 24 hours before." ], details.dig("weekly", "lines")
      wrong = ask("/details", params: { times: [ WEDNESDAY ], promo_code: "nosuch" })
      assert_equal [ "NOSUCH isn't a code we know. Check the spelling.", "Daniel has to accept first. S$80 is held on your card, not taken. #{FREE}" ], wrong.values_at("promo_line", "money_line")
      assert_equal [ nil, wrong["promo_line"] ], [ details, wrong ].map { _1.fetch("promo_refusal") }, "a code that works isn't refused"
      a_class = ask("/details", params: { times: [ WEDNESDAY ], promo_code: "summer 10", class_size: "4" })
      assert_equal [ Copy.refusal("promo_class") ] * 2, a_class.values_at("promo_line", "promo_refusal")
      assert_equal 2, wrong.dig("weekly", "lines").size, "a code that can't be used isn't in the question"

      send_it(times: [ WEDNESDAY ], learner_id: learners(:chloe).id, promo_code: "nosuch")
      assert_response :unprocessable_entity
      assert_equal [ "promo_code", "NOSUCH isn't a code we know. Check the spelling." ], response.parsed_body["error"].values_at("code", "message")
      assert_equal 0, Lesson.where(coach_profile: daniel, starts_at: Time.zone.iso8601(WEDNESDAY)).count

      sent = send_it(times: [ WEDNESDAY ], learner_id: learners(:chloe).id, promo_code: "summer 10")
      assert_response :ok
      lesson = Lesson.find(sent["lesson_ids"].sole)
      assert_equal [ code, 1 ], [ lesson.promo_code, code.uses.counted.count ]
      assert_equal 4000, Lessons::Payment.new(lesson, now: Time.current).card_cents
    end
  end

  test "the promo code row: the booking page's words while Daniel has a code running, null without one" do
    assert_nil ask.fetch("promo"), "no code of Daniel's"
    code = PromoCode.create!(code: "SUMMER10", coach_profile: daniel, percent_off: 50, weekly_weeks: 1)
    assert_equal({ "row" => "Promo code", "unset" => "Add", "label" => "Promo code",
                   "hint" => "What it takes off shows above the button.", "max" => 40 }, ask["promo"])
    code.update!(stopped_at: Time.current)
    assert_nil ask.fetch("promo"), "a stopped code"
  end

  test "the place: a suggestion's ticket gives Daniel's distance charge before asking, and the request keeps it" do
    home = Place.create!(google_place_id: "ChIJhome00", address: "1 Home Rd, Singapore")
    daniel.update!(surcharge_tiers: [ { "km" => 5, "cents" => 3000 } ], trips_start_from: "1 Home Rd", trips_start_place: home)
    with_places do
      with_trips do
        assert ask["place"]["search"]
        get "/api/v1/places", params: { q: "kallang tennis", session: "typing-1" }, headers: auth(:lisa)
        ticket = response.parsed_body["suggestions"][0]["ticket"]

        post "#{BOOKING}/place", params: { ticket: ticket, session: "typing-1" }, headers: auth(:lisa), as: :json
        assert_response :ok
        assert_equal [ "Kallang Tennis Centre", 3000 ], response.parsed_body.values_at("name", "charge_cents")
        assert_match(/\ADaniel adds a S\$30 distance charge/, response.parsed_body["charge_line"])
        post "#{BOOKING}/place", params: { ticket: "made-up" }, headers: auth(:lisa), as: :json
        assert_refused :unprocessable_entity, "place_pick"

        send_it({ times: [ SUNDAY ], location_detail: "Court 3" })
        assert_refused :unprocessable_entity, "detail_needs_place"
        assert_equal "Add the place first, then the court or meeting point.", response.parsed_body.dig("error", "message")
        assert_nil Lesson.find_by(payer: lisa, created_via: "student_booking")

        params = { times: [ SUNDAY ], place_ticket: ticket, place_charge_cents: 3000, place_session: "typing-1", location_detail: "Court 3" }
        2.times { send_it(params) }
        lesson = Lesson.find_by!(payer: lisa, created_via: "student_booking")
        assert_equal [ "Kallang Tennis Centre", "Court 3", 3000 ], [ lesson.location_name, lesson.location_detail, lesson.surcharge_cents ]
      end
    end
  end
end
