require "test_helper"

# Credit that ends, or that another booking takes, between the moment "Book now" is pressed and the moment the lesson is
# saved: nothing is booked, held or taken for another amount than the page said (spec, "Charging and credits", 13).
# Sat 12 Dec 2026, ten seconds to midnight: Lisa pays for Chloe's lessons with Daniel, S$80 an hour, and has a card.
# Her 1 h of credit can be booked with until the end of that day.
class CreditGoneAsItIsBookedTest < ActionDispatch::IntegrationTest
  PAGE = "/daniel-reyes".freeze
  APP = "/api/v1/student".freeze
  WEDNESDAY = "2026-12-16T07:00:00+08:00".freeze
  JANUARY = "2027-01-06T07:00:00+08:00".freeze
  PRICE_CHANGED = "The price changed. Check the new price and try again.".freeze
  CARD_CHANGED = "What your card pays for this lesson changed. Check it and try again.".freeze

  setup do
    travel_to t("2026-12-12 20:00")
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.find_or_create_by!(coach_profile: daniel, payer: lisa, learner: learners(:chloe)) { _1.joined_on = Date.new(2026, 9, 1) }
    CreditBatch.where(payer: lisa).update_all(expires_on: Date.new(2026, 12, 1))
    @credit = give_credit(lisa, 60, expires_on: Date.new(2026, 12, 12))
    give_card(lisa)
  end

  def daniel = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def headers = @headers ||= auth(:lisa)
  def body = response.parsed_body
  def error = body["error"]&.values_at("code", "message")
  def asked = Lesson.where(payer: lisa, status: "waiting_for_coach", created_via: %w[student_booking skipped_week])

  def on_hicoach_app
    travel_to t("2026-12-12 23:59:50")
    post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: PAGE }
  end

  # Sends the request; happens is called while it waits for Daniel's lock for the nth time, so after it began.
  def while_waiting(happens, nth = 1, &request)
    lock = CoachLock.method(:with)
    CoachLock.stub(:with, lambda { |coach, &work|
      happens.call if (nth -= 1).zero?
      lock.call(coach, &work)
    }, &request)
  end

  def past_midnight(nth = 1, &) = while_waiting(-> { travel_to t("2026-12-13 00:00:05") }, nth, &)

  def nothing_made(fake, &)
    assert_no_difference([ "Lesson.where(status: %w[waiting_for_coach confirmed]).count", "RecurringSeries.where(status: 'active').count",
                           "CreditUse.count", "Notification.count", "BookingTime.count" ], &)
    assert_empty fake.captured
    assert_empty CardPayment.where(payer: lisa).open
    assert_equal 60, @credit.reload.left_minutes
  end

  # What the booking page's script puts in the form.
  def money(**params)
    get "#{PAGE}/money", params: params
    css_select("[data-book-money-line]").sole.then { [ _1.text, _1["data-shown-cents"] ] }
  end

  test "Book now on hicoach.app: nothing is booked, and the page has the new amount, which books" do
    with_payments do |fake|
      on_hicoach_app
      line, shown = money(times: [ WEDNESDAY ])
      assert_match(/credit/, line)
      assert_equal "0", shown
      nothing_made(fake) { past_midnight { post "#{PAGE}/book", params: { times: [ WEDNESDAY ], length: "60", note: "Backhand, please.", shown_cents: shown } } }
      follow_redirect!
      assert_select ".web-error", PRICE_CHANGED
      assert_select "input[name='times[]'][checked]", 1
      assert_select "textarea[name=note]", "Backhand, please."

      line, shown = money(times: [ WEDNESDAY ])
      assert_match(/\ADaniel has to accept first\. S\$80 is held on your card/, line)
      post "#{PAGE}/book", params: { times: [ WEDNESDAY ], length: "60", shown_cents: shown }
      assert_equal [ 8000 ], asked.sole.card_payments.map(&:amount_cents)
    end
  end

  test "Book now in the app, also for a lesson whose hold comes later" do
    with_payments do |fake|
      headers
      [ WEDNESDAY, JANUARY ].each do |time|
        travel_to t("2026-12-12 23:59:50")
        details = -> { get("#{APP}/coaches/daniel-reyes/booking/details", params: { times: [ time ] }, headers: headers).then { body } }
        assert_equal 0, shown = details.call["shown_cents"]
        nothing_made(fake) { past_midnight { post "#{APP}/coaches/daniel-reyes/booking", params: { times: [ time ], shown_cents: shown }, headers: headers, as: :json } }
        assert_response :conflict
        assert_equal [ "book_price_changed", PRICE_CHANGED ], error
        assert_equal 8000, details.call["shown_cents"]
      end
    end
  end

  test "credit for a part of what is asked for: the card isn't held for more than the page said" do
    with_payments do |fake|
      travel_to t("2026-12-12 23:59:50")
      ask = ->(shown = nil) { Requests::Book.new(lisa, daniel, times: [ t("2026-12-16 07:00"), t("2027-01-06 07:00") ], now: Time.current, shown_cents: shown) }
      assert_equal 8000, ask.call.shown_cents
      nothing_made(fake) { past_midnight { assert_equal "book_price_changed", assert_raises(Requests::Refused) { ask.call("8000").call }.code } }
      assert_empty fake.held
      assert_equal 16_000, ask.call.shown_cents
    end
  end

  test "another booking takes the credit in the same moment: the second isn't booked on the card" do
    with_payments do |fake|
      headers
      other = -> { create_request(learner: :chloe, payer: lisa, starts_at: t("2027-01-06 09:00"), ends_at: t("2027-01-06 10:00")) }
      while_waiting(other) { post "#{APP}/coaches/daniel-reyes/booking", params: { times: [ WEDNESDAY ], shown_cents: 0 }, headers: headers, as: :json }
      assert_equal [ "book_price_changed", PRICE_CHANGED ], error
      assert_empty fake.held
      assert_equal [ t("2027-01-06 09:00") ], asked.pluck(:starts_at)
    end
  end

  test "a weekly booking says what a lesson costs without credit, so the end of the credit changes nothing: it is asked for" do
    with_payments do
      travel_to t("2026-12-12 23:59:50")
      weekly = Requests::Book.new(lisa, daniel, times: [ t("2026-12-16 07:00") ], repeat: true, now: Time.current, shown_cents: "8000")
      past_midnight { assert_equal 8000, weekly.call.series.sole.rate_cents }
    end
  end

  def link(**changes)
    params = ActionController::Parameters.new({ student: { learner_id: learners(:chloe).id, payer_id: lisa.id }, starts_at: WEDNESDAY, duration_minutes: 60,
                                                repeats: false, place_chosen_by: "coach", location_name: "Kallang", court_booker: "coach" }.merge(changes))
    LessonLinks::Create.new(daniel, params, now: Time.current).call
  end

  test "Accept on a lesson link on hicoach.app, the page a lesson sent in the chat opens too" do
    made = link
    with_payments do |fake|
      on_hicoach_app
      get "/l/#{made.display_code}"
      assert_select "#link-confirm input[name=shown_cents][value='0']"
      nothing_made(fake) { past_midnight { post "/l/#{made.display_code}/confirm", params: { shown_cents: "0" } } }
      follow_redirect!
      assert_select ".web-error", CARD_CHANGED
      assert_select "#link-confirm input[name=shown_cents][value='8000']"
      assert_equal "waiting_for_student", made.lesson.reload.status

      post "/l/#{made.display_code}/confirm", params: { shown_cents: "8000" }
      assert_equal [ "confirmed", [ 8000 ] ], [ made.lesson.reload.status, fake.held.map(&:last) ]
    end
  end

  test "Accept in the app, for a lesson and for a weekly lesson" do
    links = [ link, link(starts_at: "2026-12-17T09:00:00+08:00", repeats: true) ]
    with_payments do |fake|
      headers
      links.each do |made|
        travel_to t("2026-12-12 23:59:50")
        path = "#{APP}/lesson_links/#{made.display_code}"
        get path, headers: headers
        assert_equal 0, shown = body.dig("accept", "shown_cents")
        nothing_made(fake) { past_midnight { post "#{path}/accept", params: { shown_cents: shown }, headers: headers } }
        assert_response :conflict
        assert_equal [ "link_price_changed", CARD_CHANGED ], error
        get path, headers: headers
        assert_equal 8000, body.dig("accept", "shown_cents")
        assert_equal "waiting_for_student", made.first_lesson.reload.status
      end
    end
  end

  test "a link the credit pays a part of: the hold for the rest is let go, and nothing is booked" do
    made = link(duration_minutes: 90)
    with_payments do |fake|
      travel_to t("2026-12-12 23:59:50")
      assert_equal 4000, LessonLinks::Page.new(made, lisa, now: Time.current).shown_cents
      confirm = -> { LessonLinks::Confirm.new(made, lisa, now: Time.current, shown_cents: "4000").call }
      nothing_made(fake) { past_midnight(2) { assert_equal "link_price_changed", assert_raises(Requests::Refused, &confirm).code } }
      assert_equal [ [ 4000, "released" ] ], made.lesson.reload.card_payments.map { [ _1.amount_cents, _1.status ] }
    end
  end

  test "another time asked for a skipped week, on hicoach.app and in the app" do
    travel_to t("2026-12-12 23:59:50")
    week = -> { SkippedWeeks.for_user(lisa, now: Time.current).find { _1.starts_at == t("2026-12-26 11:00") } }
    said = -> { Student::SkippedWeekPage.new(week.call, lisa, now: Time.current).amounts.last(2).first.shown_cents }
    with_payments do |fake|
      headers
      assert_equal 0, said.call
      nothing_made(fake) { past_midnight { post "#{APP}/skipped_weeks/#{week.call.id}", params: { times: [ WEDNESDAY ], shown_cents: 0 }, headers: headers, as: :json } }
      assert_response :conflict
      assert_equal [ "book_price_changed", PRICE_CHANGED ], error
      assert_equal 8000, said.call

      on_hicoach_app
      nothing_made(fake) { past_midnight { post "/home/weeks/#{week.call.id}", params: { times: [ WEDNESDAY ], shown_cents: "0" } } }
      follow_redirect!
      assert_includes response.body, PRICE_CHANGED
    end
  end

  # The credit is reserved when the lesson is asked for, and stays reserved past its last day (Credits::Settle).
  test "a request the coach accepts after the credit's last day is still paid with it" do
    with_payments do |fake|
      asked_for = Requests::Book.new(lisa, daniel, times: [ t("2026-12-16 07:00") ], now: Time.current, shown_cents: "0").call.lessons.sole
      travel_to t("2026-12-14 09:00")
      Requests::AcceptBooking.new(daniel, asked_for, now: Time.current).call
      assert_equal [ "confirmed", 60, 0 ], [ asked_for.reload.status, asked_for.reserved_credit_minutes, Lessons::Payment.new(asked_for, now: Time.current).card_cents ]
      assert_empty fake.held
    end
  end

  # A lesson that is over keeps the credit it used, and takes none that is left.
  test "Pay for what is owed takes what the page said, whatever became of the credit since" do
    lesson = create_confirmed(learner: :chloe, payer: lisa, status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    UnpaidCharge.create!(lesson: lesson, payer: lisa, amount_cents: 8000, reason: "issuer_declined")
    with_payments do |fake|
      headers
      travel_to t("2026-12-12 23:59:50")
      get "#{APP}/card", headers: headers
      assert_equal 8000, shown = body["shown_cents"]
      travel_to t("2026-12-13 00:00:05")
      post "#{APP}/card/pay", params: { shown_cents: shown }, headers: headers
      assert_response :ok
      assert_equal [ 8000 ], fake.captured.map(&:last)
      assert_empty UnpaidCharge.owing.where(payer: lisa)
    end
  end
end
