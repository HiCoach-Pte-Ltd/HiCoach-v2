require "test_helper"

# A custom time on the booking page (spec, "A custom time, 11 Dec 2026"). Sat 12 Dec 2026, 8:45 am:
# Daniel teaches tennis at S$80 an hour and has no hours on Fridays; Priya has Sun 13 Dec 8:00 am.
class WebCustomTimePagesTest < ActionDispatch::IntegrationTest
  PAGE = "/daniel-reyes".freeze
  CUSTOM = "/daniel-reyes/custom".freeze

  setup { CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000) }

  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)
  def coach = coach_profiles(:daniel)

  def sign_in_as_lisa
    post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: PAGE }
    assert_redirected_to PAGE
  end

  def said = css_select("[data-part=said]").sole.text

  test "\"Custom time\" sits under the starts for someone who can book, and opens on the first free day and the length picked" do
    at_sample_time { get PAGE }
    assert_empty css_select("a.web-book-custom"), "signed out, the starts can't be picked yet"

    sign_in_as_lisa
    at_sample_time { get "#{PAGE}?length=90" }
    link = css_select("a.web-book-custom").sole
    assert_equal [ "Custom time", "/daniel-reyes/custom?minutes=90&day=2026-12-12" ], [ link.text.strip, link["href"] ]

    coach.update!(custom_times: false)
    at_sample_time { get PAGE }
    assert_empty css_select("a.web-book-custom"), "the coach turned custom times off"
  end

  test "the day, the start and the end, and at once whether the coach is free, with the price" do
    sign_in_as_lisa
    at_sample_time { get CUSTOM, params: { day: "2026-12-18", starts: "06:00", minutes: "75" } }
    assert_response :ok
    assert_equal "Tennis with Daniel, S$80 an hour", css_select(".web-head-line").sole.text
    assert_equal "Daniel has nothing on then.", said
    assert_equal "Fri 18 Dec, 6:00 to 7:15 am", css_select("[data-part=sum] .web-book-price").sole.text
    assert_equal "1 h 15 min, S$100", css_select("[data-part=sum] .web-hint").sole.text
    assert_equal "2026-12-18", css_select("#custom-day option[selected]").sole["value"]
    assert_equal [ "06:00", "6:00 am" ], css_select("#custom-starts option[selected]").sole.then { [ _1["value"], _1.text ] }
    assert_equal %w[6:30\ am 6:45\ am 7:00\ am 7:15\ am 7:30\ am 7:45\ am 8:00\ am], css_select("#custom-ends option").map(&:text)
    assert_equal "75", css_select("#custom-ends option[selected]").sole["value"]
    assert_nil css_select("[data-part=next]").sole["disabled"]
    assert_equal 29, css_select("#custom-day option").size, "the 4 weeks the page goes up to"
  end

  test "a time that clashes says the coach isn't free then, never why or who, and Next is off" do
    sign_in_as_lisa
    at_sample_time { get CUSTOM, params: { day: "2026-12-13", starts: "07:45", minutes: "60" } }
    assert_equal "Daniel isn't free 7:45 to 8:45 am.", said
    assert_includes css_select("[data-part=said]").sole["class"], "web-custom-said-clash"
    assert_equal 1, css_select("[data-part=said] svg").size, "an icon beside the words, so colour is not the only sign"
    assert css_select("[data-part=next]").sole.key?("disabled")
    assert_not_includes response.body, "Priya"
  end

  test "too soon and too far say so" do
    coach.update!(minimum_notice_hours: 24)
    sign_in_as_lisa
    at_sample_time { get CUSTOM, params: { day: "2026-12-12", starts: "21:00", minutes: "60" } }
    assert_equal "Daniel needs 24 hours' notice. Pick a later time.", said
    at_sample_time { get CUSTOM, params: { day: "2027-01-10", starts: "09:00", minutes: "60" } }
    assert_equal "Daniel takes bookings up to Sat 9 Jan. Pick an earlier day.", said
  end

  test "with no time picked it opens at 9:00 am on the day asked for, for the length picked" do
    sign_in_as_lisa
    at_sample_time { get CUSTOM, params: { day: "2026-12-16", minutes: "90" } }
    assert_equal "Wed 16 Dec, 9:00 to 10:30 am", css_select("[data-part=sum] .web-book-price").sole.text
    at_sample_time { get CUSTOM }
    assert_equal "Sat 12 Dec, 9:00 to 10:00 am", css_select("[data-part=sum] .web-book-price").sole.text, "today, with no day asked for"
    # Past 9:00 am with 2 hours' notice: the first 15 minutes after the notice.
    coach.update!(minimum_notice_hours: 2)
    travel_to(t("2026-12-12 10:05")) { get CUSTOM }
    assert_equal "Sat 12 Dec, 12:15 to 1:15 pm", css_select("[data-part=sum] .web-book-price").sole.text
  end

  test "the page asks the server again as the time changes, and gets only the form's part" do
    sign_in_as_lisa
    at_sample_time { get "#{CUSTOM}/check", params: { day: "2026-12-13", starts: "07:45", minutes: "60" } }
    assert_response :ok
    assert_equal "Daniel isn't free 7:45 to 8:45 am.", said
    assert_not_includes response.body, "<html"

    at_sample_time { get "#{CUSTOM}/check", params: { day: "2026-12-18", starts: "22:45", minutes: "120" } }
    assert_equal %w[11:15\ pm 11:30\ pm 11:45\ pm], css_select("#custom-ends option").map(&:text), "ends stay on the day"
    assert_equal "11:45 pm", css_select("#custom-ends option[selected]").sole.text, "a start late in the day keeps the longest end"
  end

  test "only someone who can book here now, while the coach takes custom times" do
    at_sample_time { get CUSTOM }
    assert_redirected_to PAGE
    at_sample_time { get "#{CUSTOM}/check" }
    assert_response :not_found

    sign_in_as_lisa
    coach.update!(custom_times: false)
    at_sample_time { get CUSTOM }
    assert_redirected_to PAGE
  end

  test "Next brings the time to the booking form, which asks for one lesson at that time" do
    sign_in_as_lisa
    time = { day: "2026-12-18", starts: "06:00", minutes: "75" }
    at_sample_time { get PAGE, params: time }
    assert_response :ok
    assert_equal "Fri 18 Dec, 6:00 to 7:15 am", css_select("form .web-book-price").sole.text
    assert_equal "/daniel-reyes/custom?day=2026-12-18&minutes=75&starts=06%3A00", css_select(".web-book-custom-change").sole["href"]
    assert_empty css_select("[name='times[]']")
    assert_empty css_select("[name=repeat]"), "a custom time is never weekly"
    assert_empty css_select("[name=length]")

    at_sample_time { post "#{PAGE}/book", params: time.merge(learner_id: learners(:chloe).id) }
    lesson = Lesson.find_by!(learner: learners(:chloe), status: "waiting_for_coach")
    assert_redirected_to "/home/lessons/#{lesson.id}"
    assert_equal [ t("2026-12-18 06:00"), t("2026-12-18 07:15"), 10_000 ], [ lesson.starts_at, lesson.ends_at, lesson.price_cents ]
  end

  test "a time that isn't free goes back to the custom time, from the form and from sending it" do
    sign_in_as_lisa
    taken = { day: "2026-12-13", starts: "07:45", minutes: "60" }
    at_sample_time { get PAGE, params: taken }
    assert_redirected_to "#{CUSTOM}?day=2026-12-13&minutes=60&starts=07%3A45"

    at_sample_time { post "#{PAGE}/book", params: taken }
    assert_redirected_to "#{CUSTOM}?day=2026-12-13&minutes=60&starts=07%3A45"
    at_sample_time { follow_redirect! }
    assert_equal "That time isn't free any more. Pick another time.", css_select(".web-error").sole.text
  end
end
