require "test_helper"

# A coach's booking page in a browser, hicoach.app/daniel-reyes (spec, "Booking a lesson" and
# "Booking from the coach's booking page", 9 Dec 2026). Sat 12 Dec 2026, 8:45 am: Daniel teaches
# tennis at S$80 an hour; Lisa pays for her daughter Chloe's lessons with him.
class WebBookingPagesTest < ActionDispatch::IntegrationTest
  PAGE = "/daniel-reyes".freeze

  setup { CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000) }

  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)
  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)

  def sign_in_as_lisa
    post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: PAGE }
    assert_redirected_to PAGE
  end

  # The booking steps on the page: those done, and the one to do.
  def steps = [ ".web-step-done", ".web-step[aria-current=step]" ].map { |kind| css_select("#{kind} .web-step-name").map { _1.children.find(&:text?)&.text.to_s } }

  # A coach's link after the move from the old app: another email makes a new, empty account, which would pay beside its old credit.
  test "for 8 weeks after the move, a login with no coach is told where its credit from the old app may be, with a way to sign out" do
    line = "Used HiCoach before? If your credit with Daniel isn't here, sign out and sign in with the email you used then, or write to hello@hicoach.app."
    newcomer = User.create!(email: "new.login@example.sg", name: "Hui Min", password: "correct-horse", whatsapp_number: "+6591110004", roles: [])
    sign_in = -> { post "/auth/password", params: { email: newcomer.email, password: "correct-horse", return_to: PAGE } }
    at_sample_time do
      get PAGE
      assert_select "#sign-in", text: /Had the old HiCoach app/, count: 0
      sign_in.call
      get PAGE
      assert_not_includes response.body, "Used HiCoach before?"

      V1Import.create!(v1_table: "users", v1_id: SecureRandom.uuid, skip_reason: "deleted", created_at: 1.day.ago)
      get PAGE
      assert_select ".web-box p", line
      assert_select ".web-box form[action='/auth'] input[name=return_to][value='#{PAGE}']"

      # Someone with a coach, Daniel or another, is in the right account.
      sign_in_as_lisa
      get PAGE
      assert_not_includes response.body, "Used HiCoach before?"
    end

    travel_to(t("2026-12-11 08:45") + 8.weeks) do
      sign_in.call
      get PAGE
      assert_not_includes response.body, "Used HiCoach before?"
    end
  end

  test "anyone sees the price, the cancellation rule and the free times; booking asks to sign in" do
    at_sample_time { get PAGE }
    assert_response :ok
    assert_includes response.body, "Tennis · S$80 an hour"
    assert_includes response.body, "Free to cancel until 24 hours before the lesson. After that you pay for the lesson in full."
    assert_includes response.body, "Rescheduling is always free, if Daniel accepts the new time."
    assert_includes response.body, "Sun 13 Dec"
    start = css_select("a.web-time[data-sign-in-for='2026-12-13T09:00:00+08:00']").sole
    assert_equal [ "#sign-in", "9:00 am", "9:00 am, sign in to book" ], [ start["href"], start.text, start["aria-label"] ], "a tap opens the sign-in"
    assert_select "#sign-in form[action='/auth/password'] input[name=return_to][value=?]", "#{PAGE}?length=60"
    assert_includes response.body, %(<s>8:00 am</s>)
    assert_includes response.body, "Sign in to book"
    assert_not_includes response.body, %(name="times[]")
  end

  # Spec, "The length of a booked lesson" and "Simpler booking screens", 11 Dec 2026.
  # D115.
  test "before signing in, the page says that only a card issued in Singapore pays; signed in, or with payments off, it doesn't" do
    said = -> { at_sample_time { get PAGE }; css_select(".web-book-policy p").map(&:text).grep(/Singapore/) }
    assert_empty said.call
    with_payments do
      assert_equal [ "Lessons are paid with a card issued in Singapore." ], said.call
      at_sample_time { sign_in_as_lisa }
      assert_empty said.call
    end
  end

  test "the length comes first, opens on 1 h, and shows the price of a lesson that long" do
    at_sample_time { get PAGE }
    assert_includes response.body, %(<p class="web-label" id="book-length">Length</p>)
    assert_includes response.body, %(<a class="web-switch-item" href="/daniel-reyes?length=60#book" aria-current="true">1 h</a>)
    assert_includes response.body, %(<p class="web-book-price">1 h, S$80</p>)
    %w[30\ min 1\ h\ 30\ min 2\ h].each { assert_includes response.body, ">#{_1}</a>" }

    at_sample_time { get "#{PAGE}?length=90" }
    assert_includes response.body, %(href="/daniel-reyes?length=90#book" aria-current="true">1 h 30 min</a>)
    assert_includes response.body, %(<p class="web-book-price">1 h 30 min, S$120</p>)
    # Sun 13 Dec: Alex has 10:00 am, so 1 h 30 min from 9:00 is crossed out, and says when Daniel isn't free.
    assert_includes response.body, %(data-taken="Daniel isn&#39;t free 9:00 to 10:30 am.")
    assert_includes response.body, %(aria-label="9:00 am, not free")

    at_sample_time { get "#{PAGE}?length=45" }
    assert_includes response.body, %(<p class="web-book-price">1 h, S$80</p>), "a length that isn't offered opens on 1 h"
  end

  # Spec, "Suggesting another time", 6 Dec 2026.
  def suggested = css_select("fieldset.web-book-day").find { _1.at_css("legend").text == "Suggested" }&.css("input")&.map { _1["data-span"] }

  test "a declined request's page opens the booking page, which suggests the nearest times that day, then the same time on other days" do
    asked = create_request(learner: :chloe, payer: lisa, starts_at: t("2026-12-16 17:30"), ends_at: t("2026-12-16 19:00"))
    at_sample_time do
      sign_in_as_lisa
      Requests::DeclineBooking.new(coach, asked, now: Time.current).call
      get "/home/lessons/#{asked.id}"
      link = css_select("a.web-button").find { _1.text == "Pick another time" }["href"]
      assert_equal "/daniel-reyes?length=90&wanted=2026-12-16T17%3A30%3A00%2B08%3A00", link

      get link
      free = css_select("fieldset[id^=day-] input").map { [ Time.zone.iso8601(_1["value"]), _1["data-span"] ] }
      wanted = t("2026-12-16 17:30")
      near = free.select { |at, _| at.to_date == wanted.to_date && at != wanted }.sort_by { |at, _| [ (at - wanted).abs, at ] }.first(3)
      same = free.select { |at, _| at.to_date != wanted.to_date && at.hour == 17 && at.min == 30 }.sort_by { |at, _| [ (at.to_date - wanted.to_date).abs, at ] }.first(6)
      assert_equal 3, near.size
      assert_equal 6, same.size
      assert_equal (near + same).map(&:last), suggested
      assert_select "a.web-switch-item[href=?]", "/daniel-reyes?length=60&wanted%5B%5D=2026-12-16T17%3A30%3A00%2B08%3A00#book"

      get PAGE
      assert_nil suggested, "nothing wanted, nothing suggested"
      get "#{PAGE}?wanted=soon"
      assert_response :ok
      assert_nil suggested
    end
  end

  test "a request nobody answered says so and offers other times; one the student took back doesn't" do
    asked = create_request(learner: :chloe, payer: lisa, starts_at: t("2026-12-16 15:00"), ends_at: t("2026-12-16 16:00"))
    at_sample_time { sign_in_as_lisa }
    travel_to(t("2026-12-16 14:30")) do
      Requests::Lapse.new(now: Time.current).call
      get "/home/lessons/#{asked.id}"
      assert_select ".web-lines p", "Daniel didn't answer in time. Nothing is charged."
      assert_select "a.web-button", "Pick another time"
      asked.cancellation.update!(reason: "request_withdrawn")
      get "/home/lessons/#{asked.id}"
      assert_select "a.web-button", text: "Pick another time", count: 0
    end
  end

  test "a lesson the coach cancelled offers other times, on hicoach.app and in the app; not when the student asked, or while it is owed for" do
    lesson = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-16 15:00"), ends_at: t("2026-12-16 16:00"))
    cancellation = Cancellation.create!(lesson: lesson, cancelled_by: coach.user, reason: "coach", inside_window: false, cancelled_at: t("2026-12-12 08:00"))
    lesson.update!(status: "cancelled")
    query = "length=60&wanted=2026-12-16T15%3A00%3A00%2B08%3A00"
    app = -> { Student::App::LessonScreen.new(Student::LessonPage.new(Lesson.find(lesson.id), lisa, now: Time.current), lisa, now: Time.current).call[:other_times] }
    with_payments do
      at_sample_time do
        sign_in_as_lisa
        %w[coach weather coach_holiday].each do |reason|
          cancellation.update!(reason: reason)
          get "/home/lessons/#{lesson.id}"
          assert_select "a.web-button[href=?]", "/daniel-reyes?#{query}", { text: "Pick another time" }, reason
          assert_equal({ label: "Pick another time", address: "/my/coaches/daniel-reyes/book?#{query}" }, app.call, reason)
        end
        owed = UnpaidCharge.create!(lesson: lesson, payer: lisa, amount_cents: 8000, reason: "issuer_declined")
        assert_nil app.call, "nothing can be booked until it is paid"
        owed.destroy!
        cancellation.update!(reason: "student")
        assert_nil app.call
        get "/home/lessons/#{lesson.id}"
        assert_select "a.web-button", text: "Pick another time", count: 0
      end
    end
  end

  test "a start taken meanwhile brings the page back with times near it, and one sent twice is one request" do
    at_sample_time do
      sign_in_as_lisa
      post "#{PAGE}/book", params: { length: "60", times: [ "2026-12-13T10:00:00+08:00", "2026-12-16T17:00:00+08:00" ] }
      follow_redirect!
      assert_select "#book-times [role=alert]", Copy.refusal("slot_not_offered")
      assert suggested.first.start_with?("Sun 13 Dec, "), "near the one that is gone, not the one still free: #{suggested.inspect}"
      assert_empty suggested.grep(/Wed 16 Dec, 5:00/)

      assert_difference -> { Lesson.waiting_for_coach.where(payer: lisa).count }, 1 do
        post "#{PAGE}/book", params: { length: "60", times: [ "2026-12-16T17:00:00+08:00" ] * 13 }
      end
    end
  end

  test "the time somebody couldn't have is still known after signing in, so times near it are suggested" do
    at_sample_time do
      get "#{PAGE}?#{{ length: 60, wanted: "2026-12-16T17:30:00+08:00" }.to_query}"
      post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: css_select("#sign-in input[name=return_to]").first["value"] }
      follow_redirect!
      assert suggested.to_a.first.to_s.start_with?("Wed 16 Dec, "), "times near the one that was gone: #{suggested.inspect}"
    end
  end

  # Joshua, 22 Dec 2026: "I clicked 30min but it took so long for the page to load". The page fetches the other
  # lengths' parts and puts them in place of its own, so they have to be what the page at that length has.
  def parts = css_select("[data-length-part]").to_h { [ _1["data-length-part"], _1.inner_html.squish ] }

  test "a length's parts are the page's own at that length, signed out and signed in, with the suggested times" do
    query = { length: "90", wanted: "2026-12-16T17:30:00+08:00" }.to_query
    at_sample_time do
      [ false, true ].each do |signed_in|
        sign_in_as_lisa if signed_in
        get "#{PAGE}?#{query}"
        page = parts
        get "#{PAGE}/times?#{query}"
        assert_response :ok
        assert_equal %w[price none times], parts.keys
        assert_equal page, parts
        assert_select "[data-length-part=price] .web-book-price", "1 h 30 min, S$120"
        assert_select "form, script", count: 0
        assert_equal signed_in, parts["times"].include?(%(name="times[]"))
        assert_select "[data-length-part=times][data-pick=?]", signed_in.to_s
        assert_equal signed_in, suggested.present?
      end
    end
  end

  test "a length's parts leave out a start taken since the page opened" do
    at_sample_time do
      sign_in_as_lisa
      get "#{PAGE}/times?length=60"
      assert_select "input[value=?]", "2026-12-16T17:00:00+08:00"
      create_confirmed(learner: :marcus, starts_at: t("2026-12-16 17:00"), ends_at: t("2026-12-16 18:00"))
      get "#{PAGE}/times?length=60"
      assert_select "input[value=?]", "2026-12-16T17:00:00+08:00", count: 0
    end
  end

  # Several are asked for as the page opens: one answered late would undo a sign-in, or lose "Booking sent".
  test "what the page asks for in the background leaves the session cookie alone, and so does the page itself" do
    at_sample_time do
      sign_in_as_lisa
      assert_includes response.headers["Set-Cookie"].to_s, "_hicoach_session"
      [ PAGE, "#{PAGE}/times?length=30", "#{PAGE}/money?length=60", "#{PAGE}/custom/check?day=2026-12-16&starts=17:00&minutes=75" ].each do |path|
        get path
        assert_response :ok, path
        assert_not_includes response.headers["Set-Cookie"].to_s, "_hicoach_session", path
      end
    end
  end

  test "a coach switched off since the page was opened reads as an address nobody has: the link doesn't work, and the way to Find a coach" do
    at_sample_time do
      sign_in_as_lisa
      get PAGE
      assert_response :ok
      coach.user.update_columns(switched_off_at: Time.current)
      pages = [ "#{PAGE}/book", "/nobody-has-this/book" ].map do |address|
        post address, params: { times: [ "2026-12-16T10:00" ], length: "60" }
        assert_response :not_found
        assert_select "h1", "This link doesn't work"
        assert_select ".web-head-line", "It may be mistyped, or not open any more."
        assert_select "main a.web-button[href='/explore']", "Find a coach"
        css_select("main").text
      end
      assert_equal 1, pages.uniq.size
    end
  end

  test "a coach's own page and one not taking bookings have no parts to give" do
    at_sample_time do
      sign_in_as_lisa
      coach.update!(user: lisa)
      get "#{PAGE}/times?length=30"
      assert_response :not_found
      assert_empty response.body
      coach.update!(user: users(:daniel))
      coach.weekly_availabilities.delete_all
      get "#{PAGE}/times?length=30"
      assert_response :not_found
    end
  end

  test "without a free start for the length the form and the steps are there but hidden, for a length that has one" do
    coach.weekly_availabilities.each { |hours| hours.update!(end_minute: hours.start_minute + 60) }
    hidden = -> { %w[form.web-book-form [data-steps]].map { |part| css_select(part).sole.key?("hidden") } }
    at_sample_time do
      sign_in_as_lisa
      get "#{PAGE}?length=120"
      assert_equal [ true, true ], hidden.call
      assert_select "[data-length-part=none] .web-book-policy"
      assert_empty parts["times"]
      get "#{PAGE}?length=60"
      assert_equal [ false, false ], hidden.call
      assert_empty parts["none"]
    end
  end

  test "with no free start for the length, the page says so and offers another length" do
    CoachHoliday.create!(coach_profile: coach, starts_on: Date.new(2026, 12, 12), ends_on: Date.new(2027, 1, 9), set_at: t("2026-12-12 08:00"))
    at_sample_time { get "#{PAGE}?length=120" }
    assert_includes response.body, "Daniel has no free 2 h times before Sun 10 Jan. Pick another length, or message Daniel to find a time."
    assert_includes response.body, ">30 min</a>"
    assert_not_includes response.body, "data-book-days"
  end

  # Piece 4 of the student pages' look, 12 Dec 2026: the free times by day, as on the move page.
  test "the days of the next 4 weeks with a free start, three shown and the rest behind a button; starts under Morning, Afternoon and Evening" do
    at_sample_time { get PAGE }
    body = response.body
    days = css_select("fieldset.web-day").map { _1["id"] }
    assert_equal %w[day-2026-12-12 day-2026-12-13 day-2026-12-14], days.first(3)
    assert_includes days, "day-2027-01-09"
    assert_not_includes days, "day-2026-12-18", "Daniel has no hours on Fridays"
    assert_not_includes days, "day-2026-12-25", "Daniel's holiday"
    assert_not_includes days, "day-2027-01-10", "past the 4 weeks"
    assert_equal days.size - 3, css_select("details.web-more-days fieldset.web-day").size
    assert_match(/Show \d+ more days/, css_select(".web-more-days").sole.text)
    assert_includes body, %(<p class="web-book-part">Morning</p>)
    assert_includes body, %(<p class="web-book-part">Evening</p>)
    # Saturday's 4:00 pm is before 5 pm.
    assert_operator body.index(%(<p class="web-book-part">Afternoon</p>)), :<, body.index("4:00 pm")
  end

  # Joshua, 23 Dec 2026: tap a day, then see that day's times.
  test "the days with free times in the next 4 weeks are there to tap, each opening its own times; a day with none is left out" do
    at_sample_time { get PAGE }
    row = css_select("[data-day-row] button")
    assert_equal [ "Sat 12 Dec", "Sat", "12" ], [ row.first["aria-label"], *row.first.css("span").map(&:text) ]
    assert_equal css_select("fieldset[data-book-day][id]").map { _1["id"] }, row.map { _1["data-day"] }
    names = row.map { _1["aria-label"] }
    assert_includes names, "Wed 23 Dec"
    assert_not_includes names, "Fri 25 Dec"
    with_month = row.select { _1.at_css(".web-day-pick-number").text.include?(" ") }
    assert_equal [ names.find { |name| name.end_with?("Jan") } ], with_month.map { _1["aria-label"] }, "only the first day of a new month says it"
    assert_match(/\A\d Jan\z/, with_month.sole.at_css(".web-day-pick-number").text)
  end

  test "the part that stays on screen has the times picked, who they are for, the money line and the button" do
    at_sample_time { sign_in_as_lisa; get PAGE }
    assert_select ".web-book-ask" do
      assert_select "[data-book-picked][hidden] .web-label", "Picked"
      assert_select "[data-book-money-line]"
      assert_select "button[type=submit]", "Book now"
      assert_select "[data-book-picked-list][data-weekly='Every week from ']"
    end
    assert_select "[data-book-form][data-sending='Sending your booking']"
    assert_equal [ "Chloe", "me", "a new child" ], css_select("input[name=learner_id]").map { _1["data-for"] }
    assert_equal [ learners(:chloe).id ], css_select("input[name=learner_id][checked]").map { _1["value"] }, "whose lesson was the last"
  end

  test "the classes anyone can join are above the free times, three of them and the rest behind a line" do
    starts = %w[2026-12-14 2026-12-15 2026-12-16 2026-12-17 2026-12-18]
    starts.each_with_index do |day, i|
      params = { starts_at: "#{day}T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 2,
                 title: "Clinic #{i + 1}", listed: i < 4, rates: [ { students: 1, hourly_rate_cents: 9000 }, { students: 2, hourly_rate_cents: 6000 } ] }
      GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: t("2026-12-12 08:45")).call
    end
    at_sample_time { get PAGE }
    body = response.body
    [ "Group classes", "Clinic 4", "2 of 2 places left", "Each student pays S$90 with 1 in the class or S$60 with 2.", "Show 1 more class" ]
      .each { assert_includes body, _1 }
    assert_not_includes body, "Clinic 5"
    assert_select ".web-classes details > summary" do
      assert_select ".web-more-open", "Show fewer classes"
      assert_select "svg.web-icon"
    end
    assert_operator body.index("Clinic 1"), :<, body.index("Free times")
  end

  test "signed in, the page lists the times to tick and who the lesson is for" do
    at_sample_time do
      sign_in_as_lisa
      get PAGE
    end
    assert_response :ok
    assert_includes response.body, %(<input type="hidden" name="length" value="60">)
    assert_includes response.body, %(type="checkbox" name="times[]" value="2026-12-13T09:00:00+08:00")
    assert_includes response.body, %(data-span="Sun 13 Dec, 9:00 to 10:00 am")
    assert_includes response.body, %(value="2026-12-16T07:30:00+08:00"), "on the half hour too"
    assert_includes response.body, %(value="2026-12-16T07:00:00+08:00")
    # Priya's lesson, Daniel's holiday, a time already past, and past the 4 weeks.
    assert_not_includes response.body, %(value="2026-12-13T08:00:00+08:00")
    assert_not_includes response.body, %(value="2026-12-25)
    assert_not_includes response.body, %(value="2026-12-12T07:00:00+08:00")
    assert_not_includes response.body, %(value="2027-01-10)
    repeat = css_select("label.web-toggle").sole
    assert_equal "Repeat every week", repeat.css("span").text
    assert_equal [ "repeat", "switch", nil ], repeat.css("input").sole.then { [ _1["name"], _1["role"], _1["checked"] ] }
    assert_not_includes response.body, "How many students?", "Daniel has no rates for classes"
    assert_includes response.body, "Who is it for?"
    assert_includes response.body, %(name="learner_id" value="#{learners(:chloe).id}")
    assert_equal "A new child", css_select("input[name=learner_id][value=new]:not([checked]) + span").sole.text
    assert_includes response.body, %(name="child_name")
    assert_select "[data-book-child] noscript", 'Only if you chose "A new child".', "the page's script hides these fields until then"
    assert_includes response.body, %(<select id="book-child-year" name="child_birth_year">)
    assert_includes response.body, %(<option value="2009">2009</option>)
    assert_includes response.body, "Daniel books the court"
    assert_includes response.body, "Book now"
    assert_not_includes response.body, "Sign in to book"
    assert_not_includes response.body, "Sport</legend>"
  end

  # Joshua, 8 and 11 Dec 2026: "A student can book a class of 4 and a friend can join it".
  test "a student books a class of up to 4, and once Daniel accepts a friend joins from its link" do
    users(:priya).update!(password: "correct-horse")
    coach.coach_sports.sole.update!(class_rates: { "2" => 6000, "3" => 5000, "4" => 5500 })
    at_sample_time do
      sign_in_as_lisa
      get PAGE
      [ "How many students?", "Just one student", "A group class of up to 4", "An hour of Tennis: S$80 alone, S$60 each with 2, S$50 each with 3, S$55 each with 4.",
        "Once Daniel accepts, you get a link to send your friends" ].each { assert_includes response.body, _1 }

      wanted = { times: [ "2026-12-16T07:00:00+08:00" ], learner_id: learners(:chloe).id, class_size: "4", court_booker: "" }
      post "#{PAGE}/book", params: wanted
      follow_redirect!
      assert_includes response.body, "Pick the place for a group class, so your friends know where to go."

      post "#{PAGE}/book", params: wanted.merge(location_name: "Kallang Tennis Centre")
      lesson = Lesson.find_by!(payer: lisa, status: "waiting_for_coach", starts_at: t("2026-12-16 07:00"))
      get "/home/lessons/#{lesson.id}"
      [ "Daniel has to accept before the class is confirmed.", "Tennis group class with Daniel<", "Up to 4 students. You get a link to send your friends once Daniel accepts.",
        "Each student pays S$80 with 1 in the class, S$60 with 2, S$50 with 3 or S$55 with 4." ].each { assert_includes response.body, _1 }

      post "/api/v1/coach/bookings/#{lesson.id}/accept", headers: auth(:daniel)
      assert_response :ok
      get "/api/v1/coach/lessons/#{lesson.id}", headers: auth(:daniel)
      assert_response :not_found

      class_path = "/g/#{lesson.reload.group_class.display_code}"
      get "/home/lessons/#{lesson.id}"
      assert_redirected_to class_path
      follow_redirect!
      [ "You started this class.", "Invite a friend", "1 of 4 taken", "1 student: S$80", "Cancel this class?",
        "You started it, so it&#39;s cancelled for everyone.", "Keep the class" ].each { assert_includes response.body, _1 }

      reset!
      post "/auth/password", params: { email: users(:priya).email, password: "correct-horse", return_to: class_path }
      post "#{class_path}/join", params: { myself: "1" }
      get class_path
      assert_includes response.body, "Your place is booked"
      assert_equal 2, lesson.group_class.joined

      reset!
      post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: class_path }
      post "#{class_path}/leave", params: { learner_id: learners(:chloe).id, scope: "this_class" }
      follow_redirect!
      assert_includes response.body, "The class on Wed 16 Dec is cancelled for everyone."
      assert_includes response.body, "This class is cancelled"
      assert_includes response.body, "You cancelled this class on Sat 12 Dec. Nobody is charged."

      reset!
      post "/auth/password", params: { email: users(:priya).email, password: "correct-horse", return_to: class_path }
      get class_path
      assert_includes response.body, "Chloe, who started the class, cancelled it. You pay nothing."
    end
  end

  test "the coach's own cancellation rule and minimum notice show" do
    coach.update!(cancellation_window_hours: 48, minimum_notice_hours: 24, reschedule_times_limit: 0)
    at_sample_time do
      sign_in_as_lisa
      get PAGE
    end
    assert_equal "Free to cancel until 48 hours before.", css_select("[data-book-money-line]").sole.text
    assert_not_includes response.body, "Rescheduling is always free"
    # Nothing sooner than 24 hours from now: Sun 13 Dec 8:45 am.
    assert_not_includes response.body, %(value="2026-12-12)
    assert_not_includes response.body, %(value="2026-12-13T07:00:00+08:00")
    assert_includes response.body, %(value="2026-12-13T09:00:00+08:00")
  end

  test "a note or place with a NUL character is kept without it, and a note that isn't text is no note" do
    at_sample_time do
      sign_in_as_lisa
      post "#{PAGE}/book", params: { times: [ "2026-12-13T09:00:00+08:00" ], learner_id: learners(:chloe).id,
                                     location_name: "Condo\u0000 court", note: "Serve\u0000 practice" }
      lesson = Lesson.find_by!(payer: lisa, status: "waiting_for_coach")
      assert_equal [ "Serve practice", "Condo court" ], [ lesson.student_note_for_coach, lesson.location_name ]
      lesson.destroy!

      post "#{PAGE}/book", params: { times: [ "2026-12-13T09:00:00+08:00" ], learner_id: learners(:chloe).id, note: [ "a" ] }
      assert_nil Lesson.find_by!(payer: lisa, status: "waiting_for_coach").student_note_for_coach
    end
  end

  test "Lisa asks for one lesson for Chloe and lands on its page" do
    at_sample_time do
      sign_in_as_lisa
      post "#{PAGE}/book", params: { times: [ "2026-12-13T09:00:00+08:00" ], learner_id: learners(:chloe).id,
                                     location_name: "Condo court, East Coast", court_booker: "student", title: "Match play", note: "Serve practice" }
      lesson = Lesson.find_by!(payer: lisa, status: "waiting_for_coach")
      assert_redirected_to "/home/lessons/#{lesson.id}"
      assert_equal [ learners(:chloe), t("2026-12-13 09:00"), t("2026-12-13 10:00"), "student_booking", "Serve practice" ],
                   [ lesson.learner, lesson.starts_at, lesson.ends_at, lesson.created_via, lesson.student_note_for_coach ]
      follow_redirect!
      assert_response :ok
      assert_select ".web-sent" do
        assert_select "h2", "Booking sent"
        assert_select "p", "Daniel has to accept before the lesson is confirmed. Daniel's answer shows here and on Home. To be told at once, get the HiCoach app."
      end
      assert_equal [ [ "Pick a time", "Book" ], [] ], steps
      assert_includes response.body, "Match play with Daniel"
      get "/home/lessons/#{lesson.id}"
      assert_select ".web-sent", false, "the tick is shown once"

      get "/home"
      assert_includes response.body, "Waiting for your coach"
      assert_select "a.web-agenda[href=?]", "/home/lessons/#{lesson.id}"
    end
  end

  test "Book now sent twice, as on a slow phone, books once and still ends on the lesson with Booking sent" do
    form = { times: [ "2026-12-13T09:00:00+08:00" ], learner_id: learners(:chloe).id }
    at_sample_time do
      sign_in_as_lisa
      assert_difference -> { Lesson.count } => 1, -> { Notification.where(user: coach.user).count } => 1 do
        2.times { post "#{PAGE}/book", params: form }
      end
      assert_redirected_to "/home/lessons/#{Lesson.find_by!(payer: lisa, status: "waiting_for_coach").id}"
      follow_redirect!
      assert_select ".web-sent h2", "Booking sent"
      assert_select ".web-error", 0
    end
  end

  # After a booking, the browser's Back would leave the time ticked behind a form that looks empty.
  test "a booking that was sent tells the booking page to start clean, and the browser never ticks a time itself" do
    at_sample_time do
      sign_in_as_lisa
      get PAGE
      assert_select "input[name='times[]']" do |boxes|
        assert_equal [ "off" ], boxes.map { _1["autocomplete"] }.uniq
      end
      assert_select "script", text: /getItem\("booking-sent"\).*form\.reset\(\)/m

      post "#{PAGE}/book", params: { times: [ "2026-12-13T09:00:00+08:00" ], learner_id: learners(:chloe).id }
      follow_redirect!
      assert_select "script", text: /setItem\("booking-sent"/
    end
  end

  test "Lisa asks for a lesson for a new child: the child needs a birth year" do
    at_sample_time do
      sign_in_as_lisa
      assert_no_difference([ "Learner.count", "Lesson.count" ]) do
        post "#{PAGE}/book", params: { times: [ "2026-12-13T09:00:00+08:00" ], learner_id: "new", child_name: "Ethan" }
      end
      assert_redirected_to "#{PAGE}#book-child-year"
      follow_redirect!
      assert_includes response.body, "Choose Ethan&#39;s birth year."

      post "#{PAGE}/book", params: { times: [ "2026-12-13T09:00:00+08:00" ], learner_id: "new", child_name: "Ethan",
                                     child_birth_year: "2019" }
      lesson = Lesson.find_by!(payer: lisa, status: "waiting_for_coach")
      assert_redirected_to "/home/lessons/#{lesson.id}"
      assert_equal [ "Ethan", 2019 ], [ lesson.learner.name, lesson.learner.birth_year ]

      get "/account/children"
      assert_includes response.body, %(Ethan <span class="web-child-age">7 this year</span>)
    end
  end

  test "several starts make several lessons of the length picked, even one that starts as another ends" do
    at_sample_time do
      sign_in_as_lisa
      post "#{PAGE}/book", params: { length: "90", times: [ "2026-12-16T07:00:00+08:00", "2026-12-16T08:30:00+08:00" ], learner_id: "" }
      assert_redirected_to "/home"
      lessons = Lesson.where(payer: lisa, status: "waiting_for_coach").order(:starts_at)
      assert_equal [ [ t("2026-12-16 07:00"), 90, 12_000 ], [ t("2026-12-16 08:30"), 90, 12_000 ] ],
                   lessons.map { [ _1.starts_at, _1.duration_minutes, _1.price_cents ] }
      assert_equal [ "Lisa Moh" ], lessons.map { _1.learner.name }.uniq
      follow_redirect!
      assert_select ".web-sent h2", "2 bookings sent"
      assert_select ".web-app-offer a", 2
      assert_select ".web-sent + .web-home-columns", 1, "right after it, which is what keeps them apart"
      assert_select ".web-sent p", "Daniel has to accept before each lesson is confirmed. Daniel's answer shows here. To be told at once, get the HiCoach app."
    end
  end

  test "starts that overlap, or a length that isn't offered, go back to the page at the length picked" do
    at_sample_time do
      sign_in_as_lisa
      post "#{PAGE}/book", params: { length: "120", times: [ "2026-12-16T07:00:00+08:00", "2026-12-16T08:00:00+08:00" ] }
      assert_redirected_to "#{PAGE}?length=120"
      follow_redirect!
      assert_includes response.body, "Two of the times you picked overlap. Pick times that don&#39;t."
      post "#{PAGE}/book", params: { length: "45", times: [ "2026-12-16T07:00:00+08:00" ] }
      assert_redirected_to PAGE
      follow_redirect!
      assert_includes response.body, "Pick how long the lesson is: 30 min, 1 h, 1 h 30 min or 2 h."
    end
    assert_empty Lesson.where(payer: lisa, status: "waiting_for_coach")
  end

  # Sun 13 Dec: Priya 8:00 to 9:00 am, Alex 10:00 to 11:00 am; Daniel travels 15 minutes.
  test "a coach with travel time: beside a lesson the first start after the gap, and the lesson keeps its length" do
    coach.update!(travel_minutes: 15)
    at_sample_time do
      get PAGE
      assert_not_includes response.body, ">9:15 am<", "1 h from 9:15 runs into the gap before Alex's lesson"
      assert_includes response.body, %(data-taken="Daniel isn&#39;t free 9:00 to 10:00 am.")

      sign_in_as_lisa
      get "#{PAGE}?length=30"
      assert_includes response.body, %(name="times[]" value="2026-12-13T09:15:00+08:00")
      post "#{PAGE}/book", params: { length: "30", times: [ "2026-12-13T09:15:00+08:00" ], learner_id: learners(:chloe).id }
      lesson = Lesson.find_by!(payer: lisa, status: "waiting_for_coach")
      assert_redirected_to "/home/lessons/#{lesson.id}"
      assert_equal [ t("2026-12-13 09:15"), t("2026-12-13 09:45"), 4000 ], [ lesson.starts_at, lesson.ends_at, lesson.price_cents ]
    end
  end

  test "repeat every week asks for a weekly lesson, listed on Your lessons" do
    at_sample_time do
      sign_in_as_lisa
      post "#{PAGE}/book", params: { length: "90", times: [ "2026-12-16T07:30:00+08:00" ], repeat: "1", learner_id: learners(:chloe).id }
      assert_redirected_to "/home"
      series = RecurringSeries.find_by!(payer: lisa, status: "waiting_for_coach")
      assert_equal [ 3, 450, 90, learners(:chloe) ], [ series.weekday, series.start_minute, series.duration_minutes, series.learner ]
      follow_redirect!
      assert_select ".web-sent h2", "Weekly booking sent"
      assert_includes response.body, "<span>Every Wednesday.</span>"
      assert_includes response.body, %(<span class="web-agenda-title">Tennis with Daniel</span>)
      assert_includes response.body, "<span>Chloe</span>"
    end
  end

  test "a time that has gone, or none picked, goes back to the times with the reason, and nothing is asked" do
    at_sample_time do
      sign_in_as_lisa
      post "#{PAGE}/book", params: { times: [ "2026-12-13T08:00:00+08:00" ] }
      assert_redirected_to "#{PAGE}?#{{ wanted: [ "2026-12-13T08:00:00+08:00" ] }.to_query}#book-times"
      follow_redirect!
      assert_includes response.body, %(role="alert")
      post "#{PAGE}/book", params: { times: [ "not a time" ] }
      assert_redirected_to "#{PAGE}#book-times"
      follow_redirect!
      assert_select "form #book-times [role=alert]", "Pick at least one time."
      assert_select "[role=alert]", 1
      assert_select "script", text: /mended\(event\.target\)/ # the line goes once a time is picked
      post "#{PAGE}/book"
      assert_redirected_to "#{PAGE}#book-times"
    end
    assert_empty Lesson.where(payer: lisa, status: "waiting_for_coach")
  end

  # Piece 4 of the student pages' look, 12 Dec 2026: a refused request says why and keeps what was picked.
  test "a refused request keeps the times, who it is for, the repeat and the words typed" do
    at_sample_time do
      sign_in_as_lisa
      post "#{PAGE}/book", params: { length: "90", times: [ "2026-12-16T07:30:00+08:00" ], repeat: "1", learner_id: "new",
                                     child_name: "Ethan", note: "Backhand please", location_name: "Kallang" }
      assert_redirected_to "#{PAGE}?length=90#book-child-year"
      follow_redirect!
    end
    assert_equal "Choose Ethan's birth year.", css_select("[role=alert]").sole.text, "beside the field, not at the top too"
    assert_equal %w[true book-error], css_select("select#book-child-year").sole.then { [ _1["aria-invalid"], _1["aria-describedby"] ] }
    assert_select ".web-book-child #book-error"
    assert css_select("input[value='2026-12-16T07:30:00+08:00']").sole.key?("checked")
    assert css_select("input[name=learner_id][value=new]").sole.key?("checked")
    assert css_select("input[name=repeat]").sole.key?("checked")
    assert_equal "Ethan", css_select("input[name=child_name]").sole["value"]
    assert_equal "Kallang", css_select("input[name=location_name]").sole["value"]
    assert_equal "Backhand please", css_select("textarea[name=note]").sole.text.strip

    at_sample_time { get PAGE }
    assert_not css_select("input[name=repeat]").sole.key?("checked"), "only the page after the refusal keeps them"
  end

  # Two sports, a class and a place picked: whatever the refusal is about, nothing has to be filled in twice.
  test "a refused request keeps the sport, the class, the place picked with its charge, the court and the promo code too" do
    CoachSport.create!(coach_profile: coach, sport: Sport.create!(name: "Badminton"), hourly_rate_cents: 5000)
    CoachSport.where(coach_profile: coach).update_all(class_rates: { "2" => 6000, "4" => 4000 })
    PromoCode.create!(code: "SUMMER10", coach_profile: coach, percent_off: 50)
    charge_for_far_places
    with_places do
      with_trips do
        at_sample_time do
          sign_in_as_lisa
          sent = { "sport_id" => sports(:tennis).id.to_s, "class_size" => "4", "court_booker" => "coach", "title" => "Volleys", "note" => "Backhand please",
                   "location_name" => "Kallang Tennis Centre", "location_detail" => "Court 3", "place_ticket" => "the-ticket", "place_charge_cents" => "3000",
                   "place_shown" => "dropped", "place_session" => "typing-1", "promo_code" => "SUMMER10",
                   "learner_id" => "new", "child_name" => "Ethan", "child_birth_year" => "2016" }
          post "#{PAGE}/book", params: sent.merge(length: "90", times: [ "2026-12-16T07:30:00+08:00" ])
          assert_redirected_to "#{PAGE}?length=90#book-promo"
          follow_redirect!
          assert_equal "90", css_select("[data-book-form] input[name=length]").sole["value"]
          assert_equal sent, form_values.slice(*sent.keys)
          assert_select "details.web-pick[open] #book-promo"
        end
      end
    end
  end

  # What the booking form would send as it stands.
  def form_values
    boxes = css_select("[data-book-form] input").reject { %w[radio checkbox].include?(_1["type"]) && !_1.key?("checked") }.to_h { [ _1["name"], _1["value"].to_s ] }
    boxes.merge(css_select("[data-book-form] select").to_h { |list| [ list["name"], list.at_css("option[selected]")&.[]("value").to_s ] },
                css_select("[data-book-form] textarea").to_h { [ _1["name"], _1.text.strip ] })
  end

  test "a child with no name is asked for it beside the field; words too long to keep are left out, and what was picked stays" do
    at_sample_time do
      sign_in_as_lisa
      picked = { length: "90", times: [ "2026-12-16T07:30:00+08:00" ], repeat: "1", learner_id: "new" }
      post "#{PAGE}/book", params: picked.merge(note: "\u{1F3BE}" * 300, title: "\u{1F3BE}" * 60)
      assert_redirected_to "#{PAGE}?length=90#book-child-name"
      follow_redirect!
      assert_equal Copy.refusal("child_name"), css_select(".web-book-child #book-error").sole.text
      assert_equal [ "", "" ], form_values.values_at("title", "note")
      assert_equal picked.except(:times).stringify_keys, form_values.slice("length", "repeat", "learner_id")
      assert css_select("input[value='2026-12-16T07:30:00+08:00']").sole.key?("checked")
    end
  end

  test "a promo code that has stopped since the page was opened is said at the top, as its row is gone" do
    at_sample_time do
      sign_in_as_lisa
      post "#{PAGE}/book", params: { times: [ "2026-12-16T07:30:00+08:00" ], promo_code: "SUMMER10" }
      follow_redirect!
    end
    assert_select "#book-promo", 0
    assert_equal [ "SUMMER10 isn't a code we know. Check the spelling." ], css_select("[role=alert]").map(&:text)
  end

  test "while HiCoach is closed nothing is booked, and the page comes back with why and what was picked" do
    coach.update!(custom_times: true)
    at_sample_time do
      sign_in_as_lisa
      pause = Pause.create!(reason: "A fault", started_at: Time.current)
      picked = { times: [ "2026-12-16T07:30:00+08:00" ], length: "90", title: "Volleys" }
      assert_no_difference "Lesson.count" do
        post "#{PAGE}/book", params: picked
        assert_redirected_to "#{PAGE}?length=90"
        follow_redirect!
        assert_equal Paused::LINE, css_select("[role=alert]").sole.text
        assert css_select("input[value='2026-12-16T07:30:00+08:00']").sole.key?("checked")
        assert_equal "Volleys", css_select("input[name=title]").sole["value"]

        post "#{PAGE}/book", params: { day: "2026-12-16", starts: "17:00", minutes: "75", title: "Volleys" }
        follow_redirect!
        assert_equal Paused::LINE, css_select("[role=alert]").sole.text
        assert_equal "Volleys", css_select("input[name=title]").sole["value"]
      end

      pause.update!(ended_at: Time.current)
      assert_difference("Lesson.count") { post "#{PAGE}/book", params: picked }
    end
  end

  test "a time Lisa has asked for already is marked, can't be picked again and is never suggested" do
    asked = "2026-12-16T18:00:00+08:00"
    at_sample_time do
      sign_in_as_lisa
      post "#{PAGE}/book", params: { times: [ asked ] }
      get PAGE, params: { wanted: "2026-12-16T18:30:00+08:00" }
    end
    marked = css_select("#day-2026-12-16 button[data-taken]").find { _1.text.include?("You asked for this") }
    assert_equal [ "6:00 pm", "You asked for this" ], marked.css(".web-time-words > span").map(&:text)
    said = "You've already asked for that time. It is on Home, under \"Waiting for your coach\"."
    assert_equal said, marked["data-taken"]
    assert_empty css_select("input[value='#{asked}']"), "nor under Suggested"
    assert_equal said, css_select("#day-2026-12-16 button[aria-label='6:30 pm, not free']").sole["data-taken"], "one that overlaps it is refused too"
    assert_select "#day-2026-12-16 input[value='2026-12-16T19:00:00+08:00']"
    assert_select "#day-2026-12-23 input[value='2026-12-23T18:00:00+08:00']"

    # The words name a place that is there.
    at_sample_time { get "/home" }
    assert_includes response.body, "Waiting for your coach"
    # Signed out, or as anyone else, it is still a free time: a request doesn't hold it.
    at_sample_time { delete "/auth"; get PAGE }
    assert_select "#day-2026-12-16 a.web-time[data-sign-in-for='#{asked}']"
  end

  test "a weekly lesson Lisa has asked for marks its time in every week" do
    at_sample_time do
      sign_in_as_lisa
      post "#{PAGE}/book", params: { times: [ "2026-12-16T18:00:00+08:00" ], repeat: "1" }
      get PAGE
    end
    %w[2026-12-16 2026-12-23].each { |day| assert_select "#day-#{day} button[data-taken] .web-time-note", "You asked for this" }
  end

  test "a day whose every free time Lisa has asked for is left out, as any day with nothing to pick" do
    at_sample_time do
      sign_in_as_lisa
      post "#{PAGE}/book", params: { times: [ "2026-12-16T18:00:00+08:00" ] }
      get PAGE
      left = css_select("#day-2026-12-16 input").map { _1["value"] }
      assert left.any?
      left.each { |time| post "#{PAGE}/book", params: { times: [ time ] } } # one that now overlaps another is refused
      get PAGE
    end
    assert_select "#day-2026-12-16", { count: 0 }, "asking again would be refused"
    assert_select "[data-day='day-2026-12-16']", count: 0
    assert_select "#day-2026-12-23"
  end

  test "with no free times at all, the page says what to do: a custom time, or a message" do
    CoachHoliday.create!(coach_profile: coach, starts_on: Date.new(2026, 12, 12), ends_on: Date.new(2027, 1, 9), set_at: t("2026-12-12 08:00"))
    at_sample_time do
      sign_in_as_lisa
      get PAGE
    end
    empty = css_select(".web-empty.web-book-none").sole
    assert_includes empty.css("a.web-book-custom").sole["class"], "web-button-secondary", "a button here, the only way on"
    assert_includes empty.text, "Daniel has no free 1 h times before Sun 10 Jan."
    assert_equal "/daniel-reyes/custom?minutes=60", empty.css("a.web-book-custom").sole["href"]
    assert_equal "Message Daniel", css_select("a.web-book-message").sole.text.strip
    assert_empty css_select("[name='times[]']")
  end

  test "signed in, the coach is in the Ink band with the way home and Message; signed out, a welcome and the way to sign in" do
    at_sample_time do
      sign_in_as_lisa
      get PAGE
    end
    head = css_select("header.web-head").sole
    assert_equal "Book Daniel Reyes", head.css("h1").sole.text.strip
    assert_equal "/home", head.css("a.web-head-back").sole["href"]
    assert_includes head.text, "Tennis · S$80 an hour"
    assert_equal "Message Daniel", head.css("a.web-book-message").sole.text.strip

    delete "/auth"
    at_sample_time { get PAGE }
    assert_empty css_select("header.web-head")
    welcome = css_select(".web-book-welcome").sole
    assert_equal "Book Daniel Reyes", welcome.css("h1").sole.text.strip
    assert_equal "Sign in to book", welcome.css("a[href='#sign-in']").sole.text.strip
    assert_equal 1, css_select("#sign-in").size
  end

  test "what the coach wrote about themselves shows as typed, after the times and before the reviews, and nothing while it is empty" do
    at_sample_time { get PAGE }
    assert_select "#book-about", 0

    coach.update!(bio: "Junior squads since 2012.\n\n<b>Clay</b> & hard courts.")
    Review.create!(coach_profile: coach, author: users(:priya), stars: 5, words: "Patient.")
    at_sample_time { get PAGE }
    about = css_select("section#book-about").sole
    assert_equal [ "About Daniel", coach.bio ], [ about.css("h2").sole.text, about.css("p").sole.text ]
    assert_operator response.body.index('id="book"'), :<, response.body.index('id="book-about"')
    assert_operator response.body.index('id="book-about"'), :<, response.body.index('id="book-reviews"')
  end

  # Slice 11, piece 3 (plan, gap choice 9): the badge with its line, the tags and the showcase video.
  test "signed out, the page shows the badge and its line, the tags in their usual order and the video behind a button" do
    key = "coaches/#{coach.id}/video/rally.mp4"
    coach.update!(verified_at: t("2026-12-01 10:00"), id_checked_at: t("2026-12-01 10:00"), tags: %w[court_booking_required kid_friendly balls_provided], video_key: key)
    at_sample_time { get PAGE }
    welcome = css_select(".web-book-welcome").sole

    badge = welcome.css("button.web-book-verified").sole
    assert_equal [ "Verified coach", "Verified Coach" ], [ badge.css(".web-sr").text, badge.css("span[aria-hidden=true]").text ]
    line = welcome.css("##{badge['aria-describedby']}").sole
    assert_equal [ "HiCoach has checked this coach's ID and coaching certificate.", "false" ], [ line.text, badge["aria-expanded"] ]
    assert_equal [ "Balls provided", "Kid-friendly", "Court booking required" ], welcome.css(".web-book-tags li").map(&:text)

    # The signed link runs out (Coach::Media::READ_LINK, 6 hours), and only the button and its fallback link
    # carry it: no player, and nothing the browser would fetch, until the button is pressed.
    url = "https://storage.example.test/#{key}?expires_in=21600"
    play = welcome.css(".web-book-video button.web-book-play").sole
    assert_equal [ url, "Watch Daniel's video", true ], [ play["data-src"], play.text.strip, play.has_attribute?("hidden") ]
    assert_includes welcome.css(".web-book-video noscript").sole.inner_html, %(href="#{url}")
    assert_not_includes response.body, "<video"
    assert_not_includes response.body, "<source"
    assert_no_match(/\ssrc="#{Regexp.escape(url)}"/, response.body)
    assert_includes response.body, %(data-gone="This video didn&#39;t load. Reload the page to try again.")
  end

  test "a coach whose ID alone was checked reads \"ID checked\", with the seal's outline and its own line" do
    coach.update!(id_checked_at: t("2026-12-01 10:00"))
    at_sample_time { get PAGE }
    assert_select "button.web-book-verified" do
      assert_select "span[aria-hidden=true]", "ID checked"
      assert_select ".web-explore-seal.is-outline", 1
    end
    assert_select "#book-verified-line", "HiCoach has checked this coach's ID."
    assert_not_includes response.body, "Verified Coach"
  end

  test "a coach without a video, tags or the badge shows none of them, and no empty place for them" do
    at_sample_time { get PAGE }
    assert_select ".web-book-verified", 0
    assert_select ".web-book-tags", 0
    assert_select ".web-book-video", 0
    assert_not_includes response.body, "HiCoach has checked"
    assert_not_includes response.body, "data-book-badge"

    coach.update!(tags: [ "court_provided" ], in_find_a_coach: false)
    at_sample_time { get PAGE }
    assert_response :ok, "the link works for a coach who took themselves out of Find a coach"
    assert_select ".web-book-verified", 0, "tags alone don't make the coach verified"
    assert_equal [ "Court provided" ], css_select(".web-book-tags li").map(&:text)
  end

  test "signed in, the badge, the tags and the video are in the Ink band with the coach" do
    coach.update!(verified_at: t("2026-12-01 10:00"), tags: %w[kid_friendly], video_key: "coaches/#{coach.id}/video/rally.mov")
    at_sample_time do
      sign_in_as_lisa
      get PAGE
    end
    head = css_select("header.web-head").sole
    assert_equal 1, head.css("button.web-book-verified").size
    assert_equal [ "Kid-friendly" ], head.css(".web-book-tags li").map(&:text)
    assert_equal "https://storage.example.test/coaches/#{coach.id}/video/rally.mov?expires_in=21600", head.css("button.web-book-play").sole["data-src"]
  end

  test "signed out, asking goes back to the page" do
    at_sample_time { post "#{PAGE}/book", params: { times: [ "2026-12-13T09:00:00+08:00" ] } }
    assert_redirected_to PAGE
    assert_empty Lesson.where(status: "waiting_for_coach", created_via: "student_booking", starts_at: t("2026-12-13 09:00"))
  end

  test "with several sports the page asks which" do
    padel = Sport.create!(name: "Padel")
    CoachSport.create!(coach_profile: coach, sport: padel, hourly_rate_cents: 9000)
    at_sample_time do
      sign_in_as_lisa
      get PAGE
      assert_includes response.body, "Padel · S$90 an hour"
      assert_includes response.body, %(name="sport_id" value="#{padel.id}")
      post "#{PAGE}/book", params: { times: [ "2026-12-13T09:00:00+08:00" ], sport_id: padel.id }
    end
    assert_equal [ padel, 9000 ], Lesson.find_by!(payer: lisa, status: "waiting_for_coach").then { [ _1.sport, _1.rate_cents ] }
  end

  test "with no card but credit, the card step says the credit pays first; Your card on its own doesn't name a coach" do
    give_credit(lisa, 60)
    with_payments do
      at_sample_time do
        sign_in_as_lisa
        post "#{PAGE}/book", params: { times: [ "2026-12-13T09:00:00+08:00", "2026-12-16T09:00:00+08:00" ] }
        assert_response :ok
        assert_select ".web-book-money", /\ADaniel has to accept first\. 1 h of your credit is used\./
        assert_select ".web-card-page p", "Lessons are paid by card, after any credit you have with Daniel. Add yours once and it is used for every lesson you book."
        alone = "Lessons are paid by card. Add yours once and it is used for every lesson you book."
        get "/account/card"
        assert_select ".web-card-page p", alone
        # Credit doesn't pay for a class.
        coach.coach_sports.sole.update!(class_rates: { "2" => 6000, "3" => 5000 })
        post "#{PAGE}/book", params: { times: [ "2026-12-13T09:00:00+08:00" ], class_size: "3", location_name: "Kallang Tennis Centre" }
        assert_select "h1", "Your card"
        assert_select ".web-card-page p", alone
      end
    end
  end

  # Joshua, 22 Dec 2026: "Pick time first".
  test "with no card yet the times show, and asking leads to the card page, which sends the same request once the card is saved" do
    with_payments do |fake|
      at_sample_time do
        sign_in_as_lisa
        get PAGE
        assert_select ".web-book-ask .web-hint", "You add a card next. Nothing is taken when you add your card."
        assert_equal [ [], [ "Pick a time" ] ], steps
        note = "Backhand, please. " * 12
        post "#{PAGE}/book", params: { length: "30", times: [ "2026-12-13T09:00:00+08:00", "2026-12-16T09:00:00+08:00" ],
                                       learner_id: "new", child_name: "Maya", child_birth_year: "2015", note: note, extra: "x" }
        assert_response :ok
        assert_select "h1", "Your card"
        assert_equal [ [ "Pick a time" ], [ "Add a card" ] ], steps
        assert_select "a.web-head-back[href=?]", "#{PAGE}?length=30"
        assert_equal [ "Sun 13 Dec, 9:00 to 9:30 am", "Wed 16 Dec, 9:00 to 9:30 am" ], css_select(".web-book-picked li").map(&:text)
        assert_select ".web-book-money", "Daniel has to accept first. S$80 is held on your card, not taken. Free to cancel until 24 hours before."
        assert_empty Lesson.where(payer: lisa, status: "waiting_for_coach", created_via: "student_booking")
        assert_empty Learner.where(name: "Maya"), "nothing is saved until the request goes out"

        post "/account/card/setup", as: :json
        intent = response.parsed_body.fetch("intent_id")
        fake.complete_setup(intent)
        # What the page has in its form is sent, as its script does.
        get PAGE
        post "#{PAGE}/book", params: { length: "30", times: [ "2026-12-13T09:00:00+08:00" ], note: note }
        fields = css_select("form#card-ask input[type=hidden]").map { [ _1["name"], _1["value"] ] }.reject { |name, _| name == "authenticity_token" }
        assert_equal [ [ "card_added", "1" ], [ "length", "30" ], [ "note", note ], [ "shown", "hours24-part" ], [ "shown_cents", "4000" ], [ "times[]", "2026-12-13T09:00:00+08:00" ] ],
                     fields.sort
        post "/account/card", params: { intent_id: intent }, as: :json
        assert_response :ok
        post "#{PAGE}/book", params: URI.encode_www_form(fields)
        assert_match %r{/home/lessons/}, response.location
        assert_equal [ note.strip ], Lesson.where(payer: lisa, status: "waiting_for_coach", created_via: "student_booking").map(&:student_note_for_coach)
        follow_redirect!
        assert_equal [ [ "Pick a time", "Add a card", "Book" ], [] ], steps
      end
    end
  end

  test "with no card yet, the card page sends a weekly booking with the price it names, and a weekly class with the page's own" do
    with_payments do
      at_sample_time do
        sign_in_as_lisa
        sent = -> { css_select("form#card-ask input[name=shown_cents]").sole["value"] }
        weekly = { times: [ "2026-12-13T09:00:00+08:00" ], repeat: "1", shown_cents: "7000" }
        post "#{PAGE}/book", params: weekly
        assert_select ".web-book-money", "S$80 a lesson. Daniel has to accept first. Free to cancel until 24 hours before."
        assert_equal "8000", sent.call

        CoachSport.where(coach_profile: coach).update_all(class_rates: { "2" => 6000, "3" => 5000 })
        post "#{PAGE}/book", params: { **weekly, class_size: "3", location_name: "Kallang Tennis Centre" }
        assert_select ".web-book-money", "Daniel has to accept first. Free to cancel until 24 hours before."
        assert_equal "7000", sent.call
      end
    end
  end

  # M159: Lisa has 1 h of credit with Daniel and no card.
  test "with credit and no card, the page asks for a card only once what is picked costs more than the credit" do
    CreditBatch.create!(payer: lisa, coach_profile: coach, sport: sports(:tennis), source: "moved", minutes: 60,
                        added_at: t("2026-12-01 10:00"), expires_on: Date.new(2027, 12, 22))
    seen = -> { [ css_select("[data-card-line]").sole, css_select("[data-card-step]").sole ].map { !_1.key?("hidden") } }
    sunday, wednesday = "2026-12-13T09:00:00+08:00", "2026-12-16T09:00:00+08:00"
    with_payments do
      at_sample_time do
        sign_in_as_lisa
        get PAGE
        assert_equal [ false, false ], seen.call, "nothing is picked yet"
        get PAGE, params: { day: "2026-12-16", starts: "07:15", minutes: "60" }
        assert_equal [ [ "Pick a time" ], [ "Book" ] ], steps

        needed = ->(**request) { get("#{PAGE}/money", params: request) && css_select("[data-book-money-line]").sole.then { [ _1.key?("data-card-needed"), _1.text ] } }
        assert_equal [ false, "Daniel has to accept first. Paid with your credit. Free to cancel until 24 hours before." ], needed.(times: [ sunday ])
        assert_equal [ true, "Daniel has to accept first. 1 h of your credit is used. S$80 is held on your card, not taken. Free to cancel until 24 hours before." ],
                     needed.(times: [ sunday, wednesday ])
        assert needed.(times: [ sunday ], repeat: "1").first
        assert_not needed.().first

        post "#{PAGE}/book", params: { times: [ sunday, wednesday ] }
        assert_select "h1", "Your card"
        assert_equal [ [ "Pick a time" ], [ "Add a card" ] ], steps
        post "#{PAGE}/book", params: { times: [ sunday ], shown_cents: "0" }
        follow_redirect!
        assert_equal [ [ "Pick a time", "Book" ], [] ], steps
      end
    end
    assert_equal [ 60 ], Lesson.where(payer: lisa, status: "waiting_for_coach", created_via: "student_booking").map(&:reserved_credit_minutes)
  end

  test "a request that can't go out is refused before a card is asked for; the card step opened again without its form is the booking page" do
    with_payments do
      at_sample_time do
        sign_in_as_lisa
        post "#{PAGE}/book", params: { times: [ "2026-12-13T08:00:00+08:00" ] }
        follow_redirect!
        assert_select "#book-times [role=alert]", Copy.refusal("slot_not_offered")
        get "#{PAGE}/book"
        assert_redirected_to PAGE
      end
    end
  end

  test "a custom time with no card yet leads to the card page too" do
    with_payments do
      at_sample_time do
        sign_in_as_lisa
        post "#{PAGE}/book", params: { day: "2026-12-16", starts: "07:15", minutes: "75", learner_id: learners(:chloe).id, note: "Backhand" }
        assert_select ".web-book-picked li", "Wed 16 Dec, 7:15 to 8:30 am"
        assert_equal %w[2026-12-16 07:15 75], %w[day starts minutes].map { |name| css_select("form#card-ask input[name=#{name}]").sole["value"] }
        back = css_select("a.web-head-back").sole["href"]
        assert_equal "#{PAGE}?day=2026-12-16&minutes=75&starts=07%3A15", back, "back to the booking, not to picking the time"
        get back
        assert css_select("input[name=learner_id][value='#{learners(:chloe).id}']").sole.key?("checked")
        assert_equal "Backhand", css_select("textarea[name=note]").sole.text.strip
      end
    end
  end

  test "while payments are on, the page asks for what is owed first" do
    with_payments do
      at_sample_time do
        sign_in_as_lisa

        UnpaidCharge.create!(lesson: lessons(:chloe_today), payer: lisa, amount_cents: 8000, reason: "issuer_declined")
        get PAGE
        assert_includes response.body, "You still have something to pay. Pay it on Your card, then book."
        assert_not_includes response.body, %(name="times[]")
      end
    end
  end

  test "Daniel sees his own page without the form; a coach with no rate takes no bookings here" do
    at_sample_time do
      post "/auth/password", params: { email: users(:daniel).email, password: "correct-horse", return_to: PAGE }
      get PAGE
    end
    assert_includes response.body, "This is your booking page."
    assert_includes response.body, "Students pick a time here"
    assert_select "a.web-book-message", 0, "nobody writes to themselves"
    assert_not_includes response.body, %(name="times[]")

    coach.coach_sports.update_all(hourly_rate_cents: nil)
    at_sample_time { get PAGE }
    assert_includes response.body, "This is your booking page. Students can&#39;t book on this page yet. Still to add: your rate."
    assert_not_includes response.body, "Students pick a time here"
    reset!
    at_sample_time { get PAGE }
    assert_includes response.body, "Daniel isn&#39;t taking bookings here yet. Message Daniel to set up a lesson."
    assert_not_includes response.body, "Sign in to book"
  end

  test "while payments are on, a lesson that is near holds the card; a declined card books nothing" do
    with_payments do |fake|
      at_sample_time do
        sign_in_as_lisa
        give_card(lisa)
        get PAGE
        assert_equal "The price of a lesson in the next 6 days is held on your card, not taken. Free to cancel until 24 hours before.",
                     css_select("[data-book-money-line]").sole.text

        fake.decline_with = "card_declined"
        post "#{PAGE}/book", params: { times: [ "2026-12-13T09:00:00+08:00" ] }
        assert_redirected_to PAGE
        follow_redirect!
        assert_includes response.body, "Your card was declined, so nothing is booked. Change your card, then book again."
        assert_empty Lesson.where(payer: lisa, status: "waiting_for_coach")

        fake.decline_with = nil
        post "#{PAGE}/book", params: { times: [ "2026-12-13T09:00:00+08:00" ] }
        lesson = Lesson.find_by!(payer: lisa, status: "waiting_for_coach")
        assert_redirected_to "/home/lessons/#{lesson.id}"
        assert_equal [ "held", 8000 ], [ lesson.card_payments.sole.status, lesson.card_payments.sole.amount_cents ]
        follow_redirect!
        assert_includes response.body, "S$80 is held on your card, not taken."
      end
    end
  end

  test "a declined card is changed from beside the message, and what was picked is there again after it" do
    with_payments do |fake|
      at_sample_time do
        sign_in_as_lisa
        give_card(lisa)
        fake.decline_with = "card_declined"
        post "#{PAGE}/book", params: { length: "60", times: [ "2026-12-13T09:00:00+08:00" ], note: "Bring balls" }
        follow_redirect!
        change = css_select("a.web-button").find { _1.text == "Change your card" }["href"]
        assert_equal "/account/card?return_to=#{CGI.escape("#{PAGE}?length=60")}", change

        get change
        assert_select ".web-head-back[href=?]", "#{PAGE}?length=60", text: "Back to your booking"
        fake.decline_with = nil
        post "/account/card/setup", as: :json
        intent = response.parsed_body["intent_id"]
        fake.complete_setup(intent, last4: "1111")
        post "/account/card", params: { intent_id: intent, return_to: "#{PAGE}?length=60" }, as: :json
        get response.parsed_body["next"]
        assert_select ".web-notice[role=status]", "Your card is saved."
        assert_select "input[name='times[]'][value='2026-12-13T09:00:00+08:00'][checked]"
        assert_select "textarea[name=note]", text: "Bring balls"
        assert_select "a", text: "Change your card", count: 0
      end
    end
  end

  test "a custom time whose card is declined has the way to change it too, and comes back to that time and what was picked" do
    coach.update!(custom_times: true)
    with_payments do |fake|
      at_sample_time do
        sign_in_as_lisa
        give_card(lisa)
        fake.decline_with = "card_declined"
        post "#{PAGE}/book", params: { day: "2026-12-16", starts: "07:15", minutes: "75", learner_id: learners(:chloe).id, note: "Bring balls" }
        back = URI(response.location).request_uri
        follow_redirect!
        assert_select "a.web-button[href=?]", "/account/card?return_to=#{CGI.escape(back)}", text: "Change your card"
        get css_select("a.web-button").find { _1.text == "Change your card" }["href"]
        assert_select ".web-head-back[href=?]", back

        get back
        assert_select "textarea[name=note]", text: "Bring balls"
        assert_select "input[name=learner_id][value='#{learners(:chloe).id}'][checked]"
      end
    end
  end

  test "a bank that wants to approve the hold: Lisa approves it on its page, and the request waits meanwhile" do
    with_payments do |fake|
      at_sample_time do
        sign_in_as_lisa
        give_card(lisa)
        fake.needs_action = true
        post "#{PAGE}/book", params: { times: [ "2026-12-13T09:00:00+08:00" ] }
        lesson = Lesson.find_by!(payer: lisa, status: "waiting_for_coach")
        assert_match %r{/account/pay/#{lesson.id}\?return_to=}, response.location
        follow_redirect!
        assert_response :ok
        assert_includes response.body, "Approve your payment"
        assert_includes response.body, "Your bank wants you to approve this payment."
        post "/account/pay/#{lesson.id}/setup", as: :json

        get "/home/lessons/#{lesson.id}"
        assert_select ".web-sent h2", "Booking sent"
        assert_includes response.body, "Your bank wants you to approve the payment for this lesson. Approve it now, so the lesson can go ahead when Daniel accepts."
        assert_includes response.body, "Approve the payment"

        post "/account/pay/#{lesson.id}/setup", as: :json
        assert_response :ok
        intent = response.parsed_body.fetch("intent_id")
        fake.approve(intent)
        post "/account/pay/#{lesson.id}", params: { intent_id: intent }, as: :json
        assert_response :ok
        assert_equal [ "held" ], lesson.card_payments.where(status: "held").pluck(:status)

        get "/home/lessons/#{lesson.id}"
        assert_not_includes response.body, "Approve it now"
        assert_includes response.body, "S$80 is held on your card, not taken."
      end
    end
  end

  test "Daniel accepts while Lisa is on her bank's page: her lesson says booked, not that he still has to accept" do
    with_payments do |fake|
      at_sample_time do
        sign_in_as_lisa
        give_card(lisa)
        fake.needs_action = true
        post "#{PAGE}/book", params: { times: [ "2026-12-13T09:00:00+08:00" ] }
        follow_redirect!
        lesson = Lesson.find_by!(payer: lisa, status: "waiting_for_coach")
        lesson.update!(status: "confirmed")

        get "/home/lessons/#{lesson.id}"
        assert_includes response.body, "Booked"
        assert_select ".web-sent", 0
        assert_not_includes response.body, "has to accept"
        assert_select "script", text: /setItem\("booking-sent"/ # the booking page still starts clean
      end
    end
  end

  test "a booking Daniel hasn't answered can be taken back, once" do
    at_sample_time do
      sign_in_as_lisa
      post "#{PAGE}/book", params: { times: [ "2026-12-13T09:00:00+08:00" ] }
      lesson = Lesson.find_by!(payer: lisa, status: "waiting_for_coach")
      page = "/home/lessons/#{lesson.id}"
      get page
      assert_includes response.body, %(action="#{page}/take_back")
      assert_includes response.body, "Take back request"

      post "#{page}/take_back"
      assert_redirected_to "/home"
      follow_redirect!
      assert_includes response.body, "You took your request back. Nothing is charged."
      assert_equal [ "cancelled", "request_withdrawn" ], [ lesson.reload.status, lesson.cancellation.reason ]

      get page
      assert_includes response.body, "You took this request back on Sat 12 Dec. Nothing is charged."
      assert_not_includes response.body, %(action="#{page}/take_back")

      # A second tap: the same answer, and no red box.
      post "#{page}/take_back"
      assert_redirected_to "/home"
      follow_redirect!
      assert_includes response.body, "You took your request back. Nothing is charged."
      assert_select ".web-error", 0

      # A booked lesson has nothing to take back.
      get "/home/lessons/#{lessons(:chloe_today).id}"
      assert_not_includes response.body, "/take_back\""
    end
  end

  # An answer is only pushed: "You'll be told" is true of a phone that takes notices, and of nobody else.
  test "Lisa's phone takes notices: told when Daniel answers, and no app is offered; with notices off, where to look" do
    at_sample_time do
      phone = give_phone(lisa)
      sign_in_as_lisa
      book = lambda do |time|
        post "#{PAGE}/book", params: { times: [ time ], learner_id: learners(:chloe).id }
        follow_redirect!
      end

      book.("2026-12-16T07:00:00+08:00")
      assert_select ".web-sent p", "Daniel has to accept before the lesson is confirmed. You'll be told when Daniel answers."
      assert_includes response.body, "If someone else is confirmed for this time first, you&#39;ll be told and can pick another time."
      assert_select ".web-app-offer", false

      phone.update!(allows_notifications: false)
      book.("2026-12-16T09:00:00+08:00")
      assert_select ".web-sent p", "Daniel has to accept before the lesson is confirmed. Daniel's answer shows here and on Home. " \
                                   "To be told at once, get the HiCoach app."
      assert_select ".web-app-offer a", 2
    end
  end

  test "a weekly request has its own page, where it can be taken back" do
    at_sample_time do
      sign_in_as_lisa
      post "#{PAGE}/book", params: { times: [ "2026-12-16T07:00:00+08:00" ], repeat: "1", learner_id: learners(:chloe).id,
                                     note: "Before school" }
      series = RecurringSeries.find_by!(payer: lisa, status: "waiting_for_coach")
      page = "/home/requests/#{series.id}"
      get "/home"
      assert_includes response.body, %(href="#{page}")

      get page
      assert_response :ok
      assert_includes response.body, "If someone else is confirmed for this time first, this page says so and you can pick another time."
      assert_select ".web-app-offer a", 2
      assert_select ".web-actions a.web-action[href='/daniel-reyes']", text: "Daniel's page"
      assert_includes response.body, "Waiting for Daniel"
      assert_select "button[data-busy='Taking it back…']", "Take back request"
      assert_select ".web-head-what", "Tennis with Daniel"
      assert_includes response.body, "Wednesdays at 7:00 am"
      assert_includes response.body, "Wed 16 Dec"
      assert_includes response.body, "S$80 a lesson"
      assert_includes response.body, "Chloe"
      assert_includes response.body, "Before school"
      assert_includes response.body, "Take back request"

      post "#{page}/take_back"
      assert_redirected_to "/home"
      follow_redirect!
      assert_includes response.body, "You took your request back. Nothing is charged."
      assert_not_includes response.body, %(href="#{page}")
      assert_equal "cancelled", series.reload.status

      get page
      assert_includes response.body, "This request is no longer waiting."
      assert_not_includes response.body, "Take back request"
      # Someone else's weekly request isn't there.
      get "/home/requests/#{recurring_series(:sarah_koh_wednesdays).id}"
      assert_response :not_found
    end
  end

  test "a weekly request Daniel accepted while its page was open can't be taken back, and the page says why" do
    at_sample_time do
      sign_in_as_lisa
      post "#{PAGE}/book", params: { times: [ "2026-12-16T07:00:00+08:00" ], repeat: "1", learner_id: learners(:chloe).id }
      series = RecurringSeries.find_by!(payer: lisa, status: "waiting_for_coach")
      series.update!(status: "active")
      post "/home/requests/#{series.id}/take_back"
      follow_redirect!
      assert_select ".web-error[role=alert]", Copy.refusal("not_waiting")
      assert_equal "active", series.reload.status
    end
  end

  test "money was taken for a request while its page was open: it isn't taken back until the page has said so" do
    give_card(lisa)
    lesson = create_request(learner: :chloe, payer: lisa, starts_at: t("2026-12-16 07:00"), ends_at: t("2026-12-16 08:00"))
    page = "/home/lessons/#{lesson.id}"
    shown = lambda do
      get page
      assert_select "form[action='#{page}/take_back'] input[name=shown]", 1
      css_select("form[action='#{page}/take_back'] input[name=shown]").sole["value"]
    end
    at_sample_time do
      sign_in_as_lisa
      before = shown.call
      CardPayment.create!(lesson: lesson, payer: lisa, payment_card: lisa.payment_cards.sole, amount_cents: 8000, charged_cents: 8000, status: "held",
                          intent_id: "int_early", held_at: Time.current, taken_early_at: Time.current)
      post "#{page}/take_back", params: { shown: before }
      follow_redirect!
      assert_select ".web-error[role=alert]", Copy.refusal("take_back_money_changed")
      assert_equal "waiting_for_coach", lesson.reload.status

      post "#{page}/take_back", params: { shown: shown.call }
      assert_equal "cancelled", lesson.reload.status
    end
  end

  test "signed out, a weekly request's page goes to the home" do
    get "/home/requests/#{recurring_series(:sarah_koh_wednesdays).id}"
    assert_redirected_to student_home_page_path(return_to: request.path)
    post "/home/requests/#{recurring_series(:sarah_koh_wednesdays).id}/take_back"
    assert_redirected_to "/home"
    assert_equal "waiting_for_coach", recurring_series(:sarah_koh_wednesdays).reload.status
  end

  # Daniel charges S$30 for a place 5 km or more from his home; the stand-in for Google measures 7.2 km.
  def charge_for_far_places
    home = Place.create!(google_place_id: "ChIJhome00", address: "1 Home Rd, Singapore")
    coach.update!(surcharge_tiers: [ { "km" => 5, "cents" => 3000 } ], trips_start_from: "1 Home Rd", trips_start_place: home)
  end

  test "Lisa searches for the place, sees Daniel's distance charge for it before asking, and the request keeps it" do
    charge_for_far_places
    with_places do
      with_trips do
        at_sample_time do
          sign_in_as_lisa
          get PAGE
          assert_includes response.body, "Search for a court, condo or address"
          assert_includes response.body, "Daniel adds a distance charge for a place 5 km or more away. It shows here when you pick the place."
          assert_includes response.body, %(name="place_ticket")

          post "/account/places", params: { q: "kallang tennis" }, as: :json
          ticket = response.parsed_body["suggestions"][0]["ticket"]
          post "#{PAGE}/place", params: { ticket: ticket, session: "typing-1" }, as: :json
          assert_response :ok
          assert_equal({ "name" => "Kallang Tennis Centre", "address" => "Kallang Tennis Centre, 52 Stadium Rd, Singapore", "charge_cents" => 3000, "shown" => "dropped",
                         "charge_line" => "Daniel adds a S$30 distance charge to each lesson here, because the place is 5 km or more from " \
                                          "where Daniel's trips start. It isn't charged if the lesson is cancelled." }, response.parsed_body)
          assert_empty Lesson.where(payer: lisa, created_via: "student_booking"), "asking about a place books nothing"

          post "#{PAGE}/place", params: { ticket: "made-up" }, as: :json
          assert_response :unprocessable_entity
          assert_equal "place_pick", response.parsed_body.dig("error", "code")

          post "#{PAGE}/book", params: { times: [ "2026-12-13T09:00:00+08:00" ], location_detail: "Court 3" }
          assert_redirected_to(/#{PAGE}/)
          follow_redirect!
          assert_includes response.body, "Add the place first, then the court or meeting point."
          assert_select "details.web-pick[open] input[name=location_detail][value=?]", "Court 3"
          assert_empty Lesson.where(payer: lisa, created_via: "student_booking")

          post "#{PAGE}/book", params: { times: [ "2026-12-13T09:00:00+08:00" ], learner_id: learners(:chloe).id, location_name: "Kallang Tennis Centre",
                                         place_ticket: ticket, place_charge_cents: "3000", place_session: "typing-1", location_detail: "Court 3" }
          lesson = Lesson.find_by!(payer: lisa, status: "waiting_for_coach")
          assert_redirected_to "/home/lessons/#{lesson.id}"
          assert_equal [ "Kallang Tennis Centre", "ChIJkallang01", "Court 3", 3000 ],
                       [ lesson.location_name, lesson.place.google_place_id, lesson.location_detail, lesson.surcharge_cents ]
          follow_redirect!
          assert_includes response.body, "Distance charge"
        end
      end
    end
  end

  test "a place's charge is only told to someone signed in; a place only typed goes back to the page while search works" do
    post "#{PAGE}/place", params: { ticket: "anything" }, as: :json
    assert_response :unauthorized

    at_sample_time do
      sign_in_as_lisa
      get PAGE
      assert_not_includes response.body, %(name="place_ticket")
      assert_includes response.body, "For example, your condo court"
      with_places do
        post "#{PAGE}/book", params: { times: [ "2026-12-13T09:00:00+08:00" ], learner_id: learners(:chloe).id, location_name: "Condo court" }
        assert_redirected_to "#{PAGE}#book-place"
        follow_redirect!
      end
    end
    assert_includes css_select("details.web-pick[open] #book-error").sole.text, "Pick the place from the suggestions."
    assert_empty Lesson.where(payer: lisa, created_via: "student_booking")
  end

  test "a login HiCoach stopped from booking sees why instead of the times, and asking books nothing" do
    BookingStop.create!(user: lisa, stopped_by: lisa, reason: "Card disputes", stopped_at: t("2026-12-11 10:00"))
    at_sample_time do
      sign_in_as_lisa
      get PAGE
      assert_includes response.body, "Your account can&#39;t book right now. Message HiCoach on WhatsApp at +65 9737 5966."
      assert_select %(a.web-button[href="https://wa.me/6597375966"]), text: "Message HiCoach"
      assert_not_includes response.body, %(name="times[]")

      post "#{PAGE}/book", params: { times: [ "2026-12-13T09:00:00+08:00" ], learner_id: learners(:chloe).id }
    end
    assert_equal Copy.refusal("account_stopped"), flash[:book_error]
    assert_not Lesson.exists?(payer: lisa, status: "waiting_for_coach")
  end

  # Links that open the app (spec, "Deep links"): the page offers the app at its foot, and Google Play's link
  # names the coach, so a fresh install on Android opens Daniel's page once Lisa signs in.
  test "the page offers the app: the App Store, and Google Play naming the coach" do
    at_sample_time { get PAGE, headers: { "User-Agent" => "Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) Mobile" } }
    assert_select "section.web-app-offer" do
      assert_select "h2", text: "The HiCoach app"
      assert_select "a[href=?]", "https://apps.apple.com/sg/app/hicoach/id6743620828", text: "App Store"
      assert_select "a[href=?]", "https://play.google.com/store/apps/details?id=com.app.hiCoach&referrer=coach%3Ddaniel-reyes",
                    text: "Google Play"
      assert_select "p", text: "On an iPhone, tap the link again once the app is installed, and this page opens in it."
    end
    at_sample_time { get PAGE, headers: { "User-Agent" => "Mozilla/5.0 (Linux; Android 16; Pixel 10) Mobile" } }
    assert_select "section.web-app-offer p", { text: /iPhone/, count: 0 }, "an Android phone isn't told what an iPhone does"

    sign_in_as_lisa
    at_sample_time { get PAGE }
    assert_select "section.web-app-offer a[href$=?]", "referrer=coach%3Ddaniel-reyes"
    assert_select "section.web-app-offer p", { text: /iPhone/, count: 0 }, "nor is a computer"

    at_sample_time do
      give_phone(lisa)
      get PAGE
    end
    assert_select "h1", "Book Daniel Reyes"
    assert_select "section.web-app-offer", { count: 0 }, "Lisa has the app"
  end

  test "Daniel's own page doesn't offer him the app" do
    at_sample_time do
      post "/auth/password", params: { email: users(:daniel).email, password: "correct-horse", return_to: PAGE }
      get PAGE
    end
    assert_select "section.web-app-offer", count: 0
  end

  test "an address typed with capitals goes to the same one in small letters, with its query" do
    get "/Daniel-Reyes?length=90"
    assert_redirected_to "/daniel-reyes?length=90"
    follow_redirect!
    assert_response :ok
    get "/Explore"
    assert_redirected_to "/explore"
  end
end
