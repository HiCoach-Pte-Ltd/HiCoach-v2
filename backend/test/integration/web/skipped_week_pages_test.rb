require "test_helper"

# A student picks another time for a skipped week in a browser (spec, "Picking another time for a
# skipped week", 9 Dec 2026). Sat 12 Dec 2026, 8:45 am: Lisa pays for her daughter Chloe's Saturday
# 11:00 am lessons with Daniel; Daniel's holiday, Thu 24 to Sun 27 Dec, skips Sat 26 Dec.
class WebSkippedWeekPagesTest < ActionDispatch::IntegrationTest
  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)
  def lisa = users(:lisa)
  def week = SkippedWeeks.for_user(lisa, now: t("2026-12-12 08:45")).find { _1.starts_at == t("2026-12-26 11:00") }
  def path = "/home/weeks/#{week.id}"

  def sign_in(user)
    post "/auth/password", params: { email: user.email, password: "correct-horse", return_to: "/home" }
    assert_redirected_to "/home"
  end

  test "the home lists the skipped week, and its page offers Daniel's free times" do
    page_path = path
    at_sample_time do
      sign_in(lisa)
      get "/home"
      assert_includes response.body, "Skipped weeks"
      assert_includes response.body, "Sat 26 Dec"
      assert_includes response.body, "11:00 am"
      # The card's time block says "No lesson"; the sentence beside it doesn't say it again.
      assert_includes response.body, %(<span class="web-agenda-length">No lesson</span>)
      assert_includes response.body, "<span>Pick another time by Sat 23 Jan.</span>"
      assert_not_includes response.body, "No lesson:"
      assert_includes response.body, %(href="#{page_path}")

      get page_path
    end
    assert_response :ok
    assert_includes response.body, "Pick another time for Sat 26 Dec"
    assert_includes response.body, "Chloe&#39;s weekly lesson with Daniel has no lesson on Sat 26 Dec at 11:00 am: Daniel is away."
    assert_includes response.body, "Pick one or more times that suit you. Daniel accepts one of them, or declines."
    assert_includes response.body, "The lesson costs S$80, as the weekly lesson does. You can pick until Sat 23 Jan."
    # Daniel is away that day, and isn't free at 11:00 on any other day: nothing to suggest.
    assert_not_includes response.body, "Suggested"
    assert_includes response.body, %(type="checkbox" name="times[]")
    assert_includes response.body, "Ask Daniel"
  end

  test "while HiCoach is closed nothing is asked for, and the page comes back with why, the times and the note" do
    page_path = path
    at_sample_time do
      sign_in(lisa)
      get page_path
      time = css_select("input[name='times[]']").first["value"]
      Pause.create!(reason: "A fault", started_at: Time.current)
      assert_no_difference "Lesson.count" do
        post page_path, params: { times: [ time ], note: "Any court" }
      end
      assert_redirected_to page_path
      follow_redirect!
      assert_equal Paused::LINE, css_select("[role=alert]").sole.text.strip
      assert css_select("input[name='times[]'][value='#{time}']").first.key?("checked")
      assert_includes response.body, "Any court"
    end
  end

  test "nothing is suggested on a day the student is away, and those days can still be picked" do
    travel_to(t("2026-12-12 08:45"))
    on_the_day = ->(slots) { slots.count { _1.value.start_with?("2026-12-19") } }
    # Daniel's free times on Sat 19 Dec are near the lesson, so moving it suggests them, until Chloe is away that day.
    move = -> { Student::MovePage.new(lessons(:chloe_dec_19), lisa, now: Time.current) }
    assert_equal 3, on_the_day.(move.call.suggestions)
    holiday = StudentHoliday.create!(learner: learners(:chloe), set_by: lisa, starts_on: "2026-12-19", ends_on: "2026-12-22")
    assert_equal 0, on_the_day.(move.call.suggestions)
    assert_operator on_the_day.(move.call.days.flat_map(&:slots)), :>, 0

    holiday.destroy!
    sign_in(lisa)
    post "/account/holidays", params: { starts_on: "2026-12-19", ends_on: "2026-12-22" }
    skipped = SkippedWeeks.for_user(lisa, now: Time.current).find { _1.starts_at == t("2026-12-19 11:00") }
    page = Student::SkippedWeekPage.new(skipped, lisa, now: Time.current)
    assert_equal 0, on_the_day.(page.suggestions)
    assert_operator on_the_day.(page.days.flat_map(&:slots)), :>, 0
  end

  test "the skipped week's own page leads to picking another time, until none can be picked" do
    travel_to(t("2026-12-12 08:45"))
    lesson = lessons(:chloe_jan_2)
    Coach::SeriesWeekSkip.new(coach_profiles(:daniel), recurring_series(:chloe_saturdays), dates: [ "2027-01-02" ], now: Time.current).call
    pick = "/home/weeks/#{SkippedWeeks.for_user(lisa, now: Time.current).find { _1.starts_at == lesson.starts_at }.id}"
    app = -> { Student::App::LessonScreen.new(Student::LessonPage.new(lesson.reload, lisa, now: Time.current), lisa, now: Time.current).call[:other_times] }
    sign_in(lisa)
    get "/home/lessons/#{lesson.id}"
    assert_includes response.body, "Daniel skipped this week. Nothing is charged."
    assert_select "a.web-button[href=?]", pick, text: "Pick another time"
    assert_equal({ label: "Pick another time", address: pick.sub("/home/", "/my/") }, app.call)

    travel_to(lesson.starts_at + SkippedWeeks::PICK_WITHIN)
    get "/home/lessons/#{lesson.id}"
    assert_select "a.web-button[href=?]", pick, count: 0
    assert_nil app.call
  end

  test "the times are grouped by day: the first three days open, the rest one tap away, every time in the form" do
    page_path = path
    days = Student::SkippedWeekPage.new(week, lisa, now: t("2026-12-12 08:45")).days
    at_sample_time do
      sign_in(lisa)
      get page_path
    end
    assert_operator days.size, :>, 3
    # Each day's name labels its times, as a section of the form.
    assert_select "fieldset.web-day legend", days.size
    assert_equal days.first(3).map(&:label), css_select("form > .web-days > fieldset.web-day legend").map { _1.text.strip }
    assert_select "details.web-more-days summary", /Show #{days.size - 3} more days/
    assert_select "details.web-more-days:not([open]) fieldset.web-day", days.size - 3
    # Every time is still a box in the same form, sent as times[].
    values = css_select("form[action='#{page_path}'] input[name='times[]']").map { _1["value"] }
    assert_equal days.flat_map(&:slots).map(&:value), values
  end

  test "asking sends the times to Daniel, and the lesson's page lists them" do
    page_path = path
    times = Student::SkippedWeekPage.new(week, lisa, now: t("2026-12-12 08:45")).days.flat_map(&:slots).first(2).map(&:value)
    at_sample_time do
      sign_in(lisa)
      post page_path, params: { times: times + [ times.first ], note: "Mornings are best" }
      lesson = Lesson.find_by!(created_via: "skipped_week")
      assert_redirected_to "/home/lessons/#{lesson.id}"
      follow_redirect!
      assert_includes response.body, "Daniel has your request. Daniel&#39;s answer shows here. To be told at once, get the HiCoach app."
      assert_select ".web-fact dt", "Times"
      assert_includes response.body, "Instead of Chloe&#39;s weekly lesson on Sat 26 Dec, which was skipped."
      assert_includes response.body, "Daniel picks one of the times offered, or declines."
      assert_equal 2, lesson.booking_times.count

      get "/home"
      assert_includes response.body, "1 other time offered. Instead of Sat 26 Dec."
      assert_not_includes response.body, "Skipped weeks"

      get page_path
      assert_response :not_found
    end
  end

  test "a time that isn't free goes back to the page with the reason" do
    page_path = path
    at_sample_time do
      sign_in(lisa)
      post page_path, params: { times: [ "2026-12-15T03:00:00+08:00" ] }
      assert_redirected_to page_path
      follow_redirect!
      assert_includes response.body, ERB::Util.html_escape(Copy.refusal("slot_not_offered"))
    end
    assert_equal 0, Lesson.where(created_via: "skipped_week").count
  end

  # Spec, "Charging and credits", 13. The page's script puts the amount for the times picked in the form.
  test "the price changes after the page was read: nothing is asked or held, and the page has the new one and what was picked" do
    travel_to t("2026-12-12 08:45")
    page_path = path
    give_card(lisa)
    sign_in(lisa)
    amounts = -> { JSON.parse(css_select("form .web-move-ask [data-week-money]").sole["data-amounts"]) }
    with_payments do |fake|
      get page_path
      # No test here runs the page's script: a bar taller than half the screen stays in the form (looked at in Chromium).
      assert_includes response.body, "web-ask-tall"
      assert_equal [ "" ], css_select("form input[type=hidden][name=shown_cents]").map { _1["value"].to_s }, "nothing is picked yet"
      late, first = amounts.call.first(2)
      assert_equal "S$80 is held on your card, not taken. For a time less than 24 hours away: once Daniel accepts, you pay for the lesson " \
                   "even if you cancel.", late["line"]
      assert_equal [ 8000, "S$80 is held on your card, not taken." ], first.values_at("shown_cents", "line")
      recurring_series(:chloe_saturdays).update!(rate_cents: 9000)

      sent = { times: [ first["from"] ], note: "Mornings are best", shown_cents: first["shown_cents"] }
      post page_path, params: sent
      assert_redirected_to page_path
      assert_empty fake.held
      assert_equal 0, Lesson.where(created_via: "skipped_week").count
      follow_redirect!
      assert_select ".web-error", "The price changed. Check the new price and try again."
      assert_equal [ first["from"] ], css_select("input[name='times[]'][checked]").map { _1["value"] }
      assert_select "textarea[name=note]", "Mornings are best"
      assert_equal 9000, amounts.call.first["shown_cents"]

      post page_path, params: sent.merge(shown_cents: 9000)
      assert_equal 9000, Lesson.find_by!(created_via: "skipped_week").card_payments.sole.amount_cents
    end
  end

  # Everything asking makes, holds or tells.
  def made
    [ Lesson.where(created_via: "skipped_week").count, BookingTime.count, CardPayment.count, CreditUse.count, Notification.count, LessonEvent.count ]
  end

  test "Ask Daniel pressed twice: the second opens the request the first made, with the same notice, and nothing is asked or held twice" do
    travel_to t("2026-12-12 08:45")
    page_path = path
    give_card(lisa)
    sign_in(lisa)
    sent = { times: %w[2026-12-14T07:00:00+08:00 2026-12-13T09:00:00+08:00], note: "Mornings are best", shown_cents: 8000 }
    with_payments do |fake|
      post page_path, params: sent
      lesson = Lesson.find_by!(created_via: "skipped_week")
      once = [ made, fake.held.size ]
      [ sent, sent.merge(times: sent[:times].reverse, note: "") ].each do |again|
        post page_path, params: again
        assert_redirected_to "/home/lessons/#{lesson.id}"
        assert_equal "Daniel has your request. Daniel's answer shows here. To be told at once, get the HiCoach app.", flash[:notice]
      end

      [ sent[:times].first(1), sent[:times] + [ "not a time" ], [] ].each do |other|
        post page_path, params: sent.merge(times: other)
        assert_response :not_found
      end
      assert_equal once, [ made, fake.held.size ]

      Requests::DeclineBooking.new(coach_profiles(:daniel), lesson, now: Time.current).call
      post page_path, params: sent
      assert_not_equal "/home/lessons/#{lesson.id}", URI(response.location).path, "a declined request is no longer waiting: this asks again"
    end
  end

  test "the second press comes while the first is being saved: it opens that request too, but not for other times" do
    travel_to t("2026-12-12 08:45")
    page_path = path
    lisas = week
    sign_in(lisa)
    first = nil
    # Read after the page's week was found and before the coach's lock.
    saving = lambda do |*, **|
      next if first

      first = :saving
      first = SkippedWeeks::Ask.new(lisa, lisas, times: [ t("2026-12-13 09:00") ], now: Time.current).call.lesson
    end
    GoogleCalendar::BusyNow.stub(:read, saving) { post page_path, params: { times: [ "2026-12-13T09:00:00+08:00" ] } }
    assert_redirected_to "/home/lessons/#{first.id}"
    assert_equal 1, made.first

    first.destroy!
    first = nil
    GoogleCalendar::BusyNow.stub(:read, saving) { post page_path, params: { times: [ "2026-12-14T07:00:00+08:00" ] } }
    assert_redirected_to "/home"
    assert_equal Copy.refusal("week_not_open"), flash[:error]
    assert_equal 1, made.first
  end

  test "the bank still wants to approve the first press's hold: the second goes to approving it as well" do
    travel_to t("2026-12-12 08:45")
    page_path = path
    give_card(lisa)
    sign_in(lisa)
    with_payments do |fake|
      fake.needs_action = true
      2.times do
        post page_path, params: { times: [ "2026-12-13T09:00:00+08:00" ] }
        lesson = Lesson.find_by!(created_via: "skipped_week")
        assert_redirected_to payment_page_path(lesson.id, return_to: "/home/lessons/#{lesson.id}")
      end
      assert_equal 1, CardPayment.count
    end
  end

  test "the other parent pressing for the same times is refused, as the request isn't theirs" do
    travel_to t("2026-12-12 08:45")
    page_path = path
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse", whatsapp_number: "+6591234567")
    ParentLinks.accept(ParentLinks.create(lisa, learners(:chloe), now: Time.current), tom, now: Time.current)
    SkippedWeeks::Ask.new(lisa, week, times: [ t("2026-12-13 09:00") ], now: Time.current).call
    sign_in(tom)
    post page_path, params: { times: [ "2026-12-13T09:00:00+08:00" ] }
    assert_response :not_found
    assert_equal 1, made.first
  end

  test "someone else's week is not found, and signed out goes to the home" do
    page_path = path
    get page_path
    assert_redirected_to student_home_page_path(return_to: request.path)
    alex = users(:alex)
    alex.update!(password: "correct-horse")
    at_sample_time do
      sign_in(alex)
      get page_path
      assert_response :not_found
      post page_path, params: { times: [ "2026-12-28T07:00:00+08:00" ] }
      assert_response :not_found
    end
    assert_equal 0, Lesson.where(created_via: "skipped_week").count
  end
  test "a week of hers that can't be picked for any more says so, not that it isn't hers" do
    page_path = path
    travel_to(t("2027-03-01 09:00")) do
      sign_in(lisa)
      get page_path
      assert_response :not_found
      assert_select "h1", "Another time can't be picked for that week any more"
      assert_not_includes response.body, "one of yours"
    end
  end
end
