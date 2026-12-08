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

  test "anyone sees the price, the cancellation rule and the free times; booking asks to sign in" do
    at_sample_time { get PAGE }
    assert_response :ok
    assert_includes response.body, "Tennis · S$80 an hour"
    assert_includes response.body, "Free to cancel until 24 hours before the lesson. After that you pay for the lesson in full."
    assert_includes response.body, "Rescheduling is always free, if Daniel accepts the new time."
    assert_includes response.body, "Sun 13 Dec"
    assert_includes response.body, %(<span class="web-slot web-slot-shown">9:00 am</span>)
    assert_includes response.body, "Sign in to book"
    assert_not_includes response.body, %(name="times[]")
  end

  test "signed in, the page lists the times to tick and who the lesson is for" do
    at_sample_time do
      sign_in_as_lisa
      get PAGE
    end
    assert_response :ok
    assert_includes response.body, "Pick one or more times. Times next to each other make one longer lesson."
    assert_includes response.body, %(type="checkbox" name="times[]" value="2026-12-13T09:00:00+08:00")
    assert_includes response.body, %(value="2026-12-16T07:00:00+08:00")
    # Priya's lesson, Daniel's holiday, a time already past, and past the 4 weeks.
    assert_not_includes response.body, %(value="2026-12-13T08:00:00+08:00")
    assert_not_includes response.body, %(value="2026-12-25)
    assert_not_includes response.body, %(value="2026-12-12T07:00:00+08:00")
    assert_not_includes response.body, %(value="2027-01-10)
    assert_includes response.body, "Repeat every week"
    assert_includes response.body, "Who is it for?"
    assert_includes response.body, %(name="learner_id" value="#{learners(:chloe).id}")
    assert_includes response.body, "Where? (optional)"
    assert_includes response.body, "Daniel books the court"
    assert_includes response.body, "Note for Daniel (optional)"
    assert_includes response.body, "Ask Daniel"
    assert_includes response.body, "Your lesson is booked once Daniel accepts."
    assert_not_includes response.body, "Sign in to book"
    assert_not_includes response.body, "Sport</legend>"
  end

  test "the coach's own cancellation rule and minimum notice show" do
    coach.update!(cancellation_window_hours: 48, minimum_notice_hours: 24, reschedule_times_limit: 0)
    at_sample_time do
      sign_in_as_lisa
      get PAGE
    end
    assert_includes response.body, "Free to cancel until 48 hours before the lesson."
    assert_not_includes response.body, "Rescheduling is always free"
    # Nothing sooner than 24 hours from now: Sun 13 Dec 8:45 am.
    assert_not_includes response.body, %(value="2026-12-12)
    assert_not_includes response.body, %(value="2026-12-13T07:00:00+08:00")
    assert_includes response.body, %(value="2026-12-13T09:00:00+08:00")
  end

  test "Lisa asks for one lesson for Chloe and lands on its page" do
    at_sample_time do
      sign_in_as_lisa
      post "#{PAGE}/book", params: { times: [ "2026-12-13T09:00:00+08:00" ], learner_id: learners(:chloe).id,
                                     location_name: "Condo court, East Coast", court_booker: "student", note: "Serve practice" }
      lesson = Lesson.find_by!(payer: lisa, status: "waiting_for_coach")
      assert_redirected_to "/home/lessons/#{lesson.id}"
      assert_equal [ learners(:chloe), t("2026-12-13 09:00"), t("2026-12-13 10:00"), "student_booking", "Serve practice" ],
                   [ lesson.learner, lesson.starts_at, lesson.ends_at, lesson.created_via, lesson.student_note_for_coach ]
      follow_redirect!
      assert_response :ok
      assert_includes response.body, "Daniel has your request. You&#39;ll be told when Daniel answers."

      get "/home"
      assert_includes response.body, "Waiting for your coach"
      assert_includes response.body, "Daniel hasn&#39;t confirmed yet."
    end
  end

  test "several times make several requests, and two in a row one longer lesson" do
    at_sample_time do
      sign_in_as_lisa
      post "#{PAGE}/book", params: { times: [ "2026-12-13T09:00:00+08:00", "2026-12-16T07:00:00+08:00", "2026-12-16T08:00:00+08:00" ],
                                     learner_id: "" }
      assert_redirected_to "/home"
      lessons = Lesson.where(payer: lisa, status: "waiting_for_coach").order(:starts_at)
      assert_equal [ 60, 120 ], lessons.map(&:duration_minutes)
      assert_equal [ "Lisa Moh" ], lessons.map { _1.learner.name }.uniq
      follow_redirect!
      assert_includes response.body, "Daniel has your 2 requests. You&#39;ll be told when Daniel answers."
    end
  end

  test "repeat every week asks for a weekly lesson, listed on Your lessons" do
    at_sample_time do
      sign_in_as_lisa
      post "#{PAGE}/book", params: { times: [ "2026-12-16T07:00:00+08:00" ], repeat: "1", learner_id: learners(:chloe).id }
      assert_redirected_to "/home"
      series = RecurringSeries.find_by!(payer: lisa, status: "waiting_for_coach")
      assert_equal [ 3, 420, 60, learners(:chloe) ], [ series.weekday, series.start_minute, series.duration_minutes, series.learner ]
      follow_redirect!
      assert_includes response.body, "Daniel has your weekly request. You&#39;ll be told when Daniel answers."
      assert_includes response.body, "Wednesdays at 7:00 am, from Wed 16 Dec"
      assert_includes response.body, "Tennis lesson with Daniel, for Chloe"
    end
  end

  test "a time that has gone goes back to the page with the reason, and nothing is asked" do
    at_sample_time do
      sign_in_as_lisa
      post "#{PAGE}/book", params: { times: [ "2026-12-13T08:00:00+08:00" ] }
      assert_redirected_to PAGE
      follow_redirect!
      assert_includes response.body, %(role="alert")
      post "#{PAGE}/book", params: { times: [ "not a time" ] }
      assert_redirected_to PAGE
      follow_redirect!
      assert_includes response.body, "Pick at least one time, and no more than 12."
      post "#{PAGE}/book"
      assert_redirected_to PAGE
    end
    assert_empty Lesson.where(payer: lisa, status: "waiting_for_coach")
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

  test "while payments are on, the page asks for a card first, and for what is owed" do
    with_payments do
      at_sample_time do
        sign_in_as_lisa
        get PAGE
        assert_includes response.body, "Add a card to book"
        assert_includes response.body, %(href="/account/card?return_to=/daniel-reyes")
        assert_not_includes response.body, %(name="times[]")

        give_card(lisa)
        get PAGE
        assert_includes response.body, %(name="times[]")

        UnpaidCharge.create!(lesson: lessons(:chloe_today), payer: lisa, amount_cents: 8000, reason: "issuer_declined")
        get PAGE
        assert_includes response.body, "A lesson you&#39;ve had isn&#39;t paid for yet. Pay for it on Your card, then book."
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
    assert_not_includes response.body, %(name="times[]")

    coach.coach_sports.update_all(hourly_rate_cents: nil)
    reset!
    at_sample_time { get PAGE }
    assert_includes response.body, "Daniel isn&#39;t taking bookings here yet. Message Daniel to set up a lesson."
    assert_not_includes response.body, "Sign in to book"
  end
end
