require "test_helper"

# HiCoach closed for a short while (Paused; spec, "Closed for a short while"), as people meet it in the app and on
# hicoach.app.
class PausedTest < ActionDispatch::IntegrationTest
  # Every address that changes something and still works while HiCoach is closed. A new one belongs here when it is
  # about what is booked already or about the person themselves; in Paused::STARTS when it books, buys, saves a card or
  # makes an account; in Paused::TAKES when it takes money for what is booked.
  STAYS = {
    "api/v1/apple_callbacks" => %w[create],
    "api/v1/calendar_phones" => %w[busy destroy sync update],
    "api/v1/coach/account_closures" => %w[create],
    "api/v1/coach/bank_accounts" => %w[update],
    "api/v1/coach/booking_pages" => %w[update],
    "api/v1/coach/bookings" => %w[accept decline],
    "api/v1/coach/calendars" => %w[connect destroy update],
    "api/v1/coach/cancellations" => %w[create],
    "api/v1/coach/conversation_messages" => %w[create],
    "api/v1/coach/conversations" => %w[block create people read report unblock],
    "api/v1/coach/disagreements" => %w[add_files create start_file],
    "api/v1/coach/class_disagreements" => %w[add_files create start_file],
    "api/v1/coach/group_classes" => %w[agree_no_show agree_weather cancel create decline_no_show decline_weather hide late_cancel terms update weather_report words],
    "api/v1/coach/holidays" => %w[create destroy update],
    "api/v1/coach/invited_students" => %w[create destroy sent],
    "api/v1/coach/lesson_reschedule_requests" => %w[create],
    "api/v1/coach/lessons" => %w[place_charge update],
    "api/v1/coach/lost_holds" => %w[agree decline],
    "api/v1/coach/media" => %w[attach remove uploads],
    "api/v1/coach/no_show_reports" => %w[agree decline],
    "api/v1/coach/package_links" => %w[destroy],
    "api/v1/coach/packages" => %w[create destroy update],
    "api/v1/coach/price_changes" => %w[destroy],
    "api/v1/coach/promo_codes" => %w[create destroy],
    "api/v1/coach/rain_notices" => %w[read],
    "api/v1/coach/requests" => %w[snooze],
    "api/v1/coach/reschedule_requests" => %w[accept decline],
    "api/v1/coach/reviews" => %w[report],
    "api/v1/coach/series" => %w[accept decline],
    "api/v1/coach/settings" => %w[update],
    "api/v1/coach/setups" => %w[invite_done],
    "api/v1/coach/skipped_weeks" => %w[create],
    "api/v1/coach/sports" => %w[class_rates create destroy update],
    "api/v1/coach/student_holidays" => %w[create destroy update],
    "api/v1/coach/student_no_shows" => %w[create destroy],
    "api/v1/coach/student_notes" => %w[update],
    "api/v1/coach/students" => %w[index],
    "api/v1/coach/travel" => %w[create],
    "api/v1/coach/waivers" => %w[create],
    "api/v1/coach/weather_reports" => %w[agree create decline],
    "api/v1/coach/weekly_hours" => %w[update use_usual],
    "api/v1/coach/withdrawals" => %w[create],
    "api/v1/devices" => %w[create destroy],
    "api/v1/google_calendars" => %w[finish],
    "api/v1/live_tickets" => %w[create],
    "api/v1/me" => %w[parent update],
    "api/v1/notification_settings" => %w[update],
    "api/v1/notifications" => %w[read],
    "api/v1/password_resets" => %w[create finish],
    "api/v1/passwords" => %w[create],
    "api/v1/places" => %w[create index],
    "api/v1/sessions" => %w[apple create destroy destroy_all google],
    "api/v1/sign_in_codes" => %w[create finish],
    "api/v1/student/account_closures" => %w[create],
    "api/v1/student/bookings" => %w[place],
    "api/v1/student/calendars" => %w[connect destroy],
    "api/v1/student/cards" => %w[create],
    "api/v1/student/chats" => %w[block create read report unblock],
    "api/v1/student/children" => %w[create destroy parent_link remove_parent update],
    "api/v1/student/class_no_shows" => %w[create take_back],
    "api/v1/student/class_weather_reports" => %w[create],
    "api/v1/student/disagreements" => %w[add_files create start_file],
    "api/v1/student/class_disagreements" => %w[add_files create start_file],
    "api/v1/student/favourites" => %w[destroy update],
    "api/v1/student/group_classes" => %w[leave stop_waiting wait_way],
    "api/v1/student/holidays" => %w[create destroy update],
    "api/v1/student/lesson_changes" => %w[accept cancel decline move take_back take_back_request],
    "api/v1/student/lesson_links" => %w[decline place],
    "api/v1/student/no_shows" => %w[create take_back],
    "api/v1/student/package_links" => %w[pay],
    "api/v1/student/packages" => %w[off],
    "api/v1/student/payments" => %w[create],
    "api/v1/student/reports" => %w[create],
    "api/v1/student/reviews" => %w[destroy report update],
    "api/v1/student/weather_reports" => %w[create],
    "api/v1/student/weekly_requests" => %w[take_back],
    "web/account_closures" => %w[create],
    "web/accounts" => %w[name parent update_whatsapp whatsapp_number],
    "web/booking_pages" => %w[keep place],
    "web/calendars" => %w[connect disconnect turn_off],
    "web/cards" => %w[create],
    "web/chats" => %w[block create live_ticket report unblock],
    "web/children" => %w[create parent_link remove remove_parent update],
    "web/class_no_shows" => %w[create take_back],
    "web/class_weather_reports" => %w[create],
    "web/disagreements" => %w[add_files create start_file],
    "web/class_disagreements" => %w[add_files create start_file],
    "web/emails" => %w[start stop],
    "web/favourites" => %w[create destroy],
    "web/group_classes" => %w[leave stop_waiting wait_way],
    "web/holidays" => %w[change create remove],
    "web/home" => %w[cancel_lesson take_back take_back_weekly],
    "web/lesson_links" => %w[decline place],
    "web/lesson_moves" => %w[create take_back],
    "web/lesson_requests" => %w[accept decline],
    "web/no_shows" => %w[create take_back],
    "web/package_links" => %w[card pay promo],
    "web/package_renewals" => %w[off],
    "web/parent_links" => %w[join],
    "web/password_resets" => %w[create finish],
    "web/passwords" => %w[update],
    "web/payments" => %w[create],
    "web/places" => %w[index],
    "web/reports" => %w[create],
    "web/reviews" => %w[destroy save],
    "web/sessions" => %w[apple create destroy google],
    "web/sign_in_codes" => %w[create destroy finish],
    "web/sign_outs" => %w[create],
    "web/weather_reports" => %w[create]
  }.freeze

  def lisa = users(:lisa)

  def close(**choices) = Pause.create!(reason: "A fault", started_at: Time.current, **choices)

  def web_sign_in(user = lisa, password: "correct-horse")
    post "/auth/password", params: { email: user.email, password: password, return_to: "/account" }
  end

  def google(email, path: "/api/v1/sessions/google", **params)
    claims = { uid: "g-#{email}", email: email, name: "New Person", hd: nil }
    Identity::GoogleToken.stub(:verify, claims) { post path, params: { id_token: "x", credential: "x", **params }, as: :json }
  end

  test "every address that changes something is decided: it starts something new, takes money, or stays open" do
    writes = Rails.application.routes.routes.reject { _1.verb.in?([ "GET", "" ]) }.map { _1.defaults.values_at(:controller, :action) }
                  .select { |controller, _| controller&.start_with?("api/", "web/") }.uniq
    decided = [ Paused::STARTS, Paused::TAKES, STAYS ].flat_map { |list| list.flat_map { |controller, actions| actions.map { [ controller, _1 ] } } }

    assert_equal [], writes - decided, "Decide what this does while HiCoach is closed for a short while (STAYS above says how)."
    assert_equal [], decided - writes, "No such address any more."
    assert_equal decided.uniq, decided
  end

  test "in the app nothing new is booked, and the answer is the sentence the app shows" do
    headers = auth(:lisa)
    close
    [ "coaches/#{coach_profiles(:daniel).slug}/booking", "card/setup" ].each do |path|
      post "/api/v1/student/#{path}", headers: headers, as: :json
      assert_response :service_unavailable
      assert_equal({ "code" => "hicoach_closed", "message" => Paused::LINE }, response.parsed_body["error"])
    end

    get "/api/v1/student/home", headers: headers
    assert_response :ok
  end

  test "on hicoach.app a booking is refused on a page, a card in the form's own answer, and every page says it is closed" do
    with_payments do |fake|
      web_sign_in
      close
      assert_no_difference "Lesson.count" do
        post "/#{coach_profiles(:daniel).slug}/book", params: { starts: [ "2026-12-15T10:00:00+08:00" ] }
      end
      assert_response :service_unavailable
      assert_select "h1", "HiCoach is closed for a short while"

      post "/account/card/setup", as: :json
      assert_response :service_unavailable
      assert_equal Paused::LINE, response.parsed_body["error"]

      get "/home"
      assert_response :ok
      assert_select ".web-closed", Paused::BANNER

      Pause.standing.sole.update!(ended_at: Time.current)
      get "/home"
      assert_select ".web-closed", count: 0
      post "/account/card/setup", as: :json
      assert_response :ok
      assert fake
    end
  end

  # Saves a card as the page does: the form's setup, Airwallex's form, then the answer.
  def save_card(fake)
    post "/account/card/setup", as: :json
    assert_response :ok
    intent = response.parsed_body.fetch("intent_id")
    fake.complete_setup(intent)
    post "/account/card", params: { intent_id: intent, shown_cents: 8000 }, as: :json
    assert_response :ok
  end

  # A lesson of Sarah's on Tue 15 Dec at 10 am, and nothing to pay it with.
  def booked_without_card
    users(:sarah_koh).update!(password: "correct-horse")
    create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
  end

  test "a lesson booked before still gets its card: it can be saved, in the app too, and is held by the next run" do
    lesson = booked_without_card
    travel_to t("2026-12-12 08:45")
    with_payments do |fake|
      web_sign_in(users(:sarah_koh))
      headers = auth(:sarah_koh)
      close
      get "/home"
      assert_select ".web-closed", Paused::CARD_BANNER
      post "/api/v1/student/card/setup", headers: headers, as: :json
      assert_response :ok
      save_card(fake)
      assert_empty lesson.card_payments
      CardHoldsJob.perform_now
      assert_equal "held", lesson.card_payments.sole.status

      # Nothing waits for a card any more.
      post "/account/card/setup", as: :json
      assert_response :service_unavailable
      get "/home"
      assert_select ".web-closed", Paused::BANNER
    end
  end

  test "a card for a place in a class can be saved too, and not for a lesson that is only asked for" do
    sarah = users(:sarah_koh)
    lesson = booked_without_card
    lesson.update!(status: "waiting_for_coach")
    travel_to t("2026-12-12 08:45")
    with_payments do
      web_sign_in(sarah)
      close
      post "/account/card/setup", as: :json
      assert_response :service_unavailable

      group_class = GroupClass.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), title: "Clinic", capacity: 4, min_students: 1,
                                       starts_at: t("2026-12-16 10:00"), ends_at: t("2026-12-16 11:00"), location_name: "Kallang")
      group_class.places.create!(learner: learners(:sarah_koh), payer: sarah, status: "confirmed")
      post "/account/card/setup", as: :json
      assert_response :ok
    end
  end

  test "with the cards stopped a saved card holds and pays nothing, the lesson outlives its deadline, and is held once they go on" do
    sarah = users(:sarah_koh)
    lesson = booked_without_card
    taught = create_confirmed(learner: :sarah_koh, status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    owed = UnpaidCharge.create!(lesson: taught, payer: sarah, amount_cents: 8000, reason: "no_card")
    travel_to t("2026-12-14 09:00")
    with_payments do |fake|
      web_sign_in(sarah)
      pause = close(cards_stopped: true)
      get "/account/card"
      assert_no_match "taken from the card you add", response.body
      save_card(fake)
      get "/account/card"
      assert_select "#card-owed ~ .web-hint", "You can't book another lesson until this is paid. You can pay it once HiCoach is open again."
      assert_select "form[action='/account/card/pay']", 0
      travel_to t("2026-12-14 12:00")
      [ CardHoldsJob, CardChargesJob ].each(&:perform_now)
      assert_equal [ "confirmed", false, [], [] ], [ lesson.reload.status, owed.reload.paid?, fake.held, fake.captured ].map { _1.respond_to?(:to_a) ? _1.to_a : _1 }

      pause.update!(ended_at: Time.current)
      2.times { CardHoldsJob.perform_now }
      assert_equal [ "confirmed", [ "held" ] ], [ lesson.reload.status, lesson.card_payments.pluck(:status) ]
      assert_not owed.reload.paid?, "it is paid by Pay now, as always"
      get "/account/card"
      assert_select "form[action='/account/card/pay'] button", "Pay S$80 now"
    end
  end

  # What "Your card" says of S$80 owed for a lesson, on hicoach.app and in the app: the hint, then whether each offers the
  # bank's approval.
  def owed_words(headers)
    get "/account/card"
    web = [ css_select("#card-owed ~ .web-hint").text, css_select("a").any? { _1.text == Student::CardPage::APPROVE } ]
    get "/api/v1/student/card", headers: headers
    owed = response.parsed_body.fetch("owed")
    assert_equal web, [ owed["hint"], owed["lines"].sole["approve"].present? ]
    web
  end

  def owed_by_sarah(reason)
    taught = create_confirmed(learner: :sarah_koh, status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    UnpaidCharge.create!(lesson: taught, payer: users(:sarah_koh), amount_cents: 8000, reason: reason)
    users(:sarah_koh).update!(password: "correct-horse")
    travel_to t("2026-12-14 09:00")
    web_sign_in(users(:sarah_koh))
    auth(:sarah_koh)
  end

  test "the bank's approval of what is owed isn't offered while the cards are stopped, and is while they are on" do
    with_payments do
      give_card(users(:sarah_koh))
      headers = owed_by_sarah("needs_approval")
      pause = close(cards_stopped: true)
      assert_equal [ "You can't book another lesson until this is paid. You can pay it once HiCoach is open again.", false ], owed_words(headers)
      pause.update!(cards_stopped: false)
      assert_equal [ "You can't book another lesson until this is paid. Pay now with your card.", true ], owed_words(headers)
    end
  end

  test "whoever owes and can't save a card while HiCoach is closed isn't told that a new card pays it" do
    with_payments do
      headers = owed_by_sarah("no_card")
      pause = close
      assert_equal "You can't book another lesson until this is paid. You can add a card and pay it once HiCoach is open again.", owed_words(headers).first
      post "/account/card/setup", as: :json
      assert_response :service_unavailable

      # With something booked they may save one, and it does pay it.
      create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
      assert_equal "You can't book another lesson until this is paid. It is taken from the card you add.", owed_words(headers).first
      Lesson.where(status: "confirmed").destroy_all
      pause.update!(ended_at: Time.current)
      assert_equal "You can't book another lesson until this is paid. It is taken from the card you add.", owed_words(headers).first
    end
  end

  test "a bank's approval that was under way finishes, and what is booked can still be paid for unless cards are stopped" do
    sarah = users(:sarah_koh)
    sarah.update!(password: "correct-horse")
    give_card(sarah)
    lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
    with_payments do |fake|
      travel_to t("2026-12-12 08:45") do
        web_sign_in(sarah)
        pause = close
        post "/account/pay/#{lesson.id}/setup", as: :json
        assert_response :ok
        intent = response.parsed_body.fetch("intent_id")

        pause.update!(cards_stopped: true)
        post "/account/pay/#{lesson.id}/setup", as: :json
        assert_response :service_unavailable

        fake.approve(intent)
        post "/account/pay/#{lesson.id}", params: { intent_id: intent }, as: :json
        assert_response :ok
        assert_equal "held", lesson.card_payments.find_by!(intent_id: intent).status
      end
    end
  end

  test "changing how you wait for a class gives no place and holds no card, in the app or on hicoach.app, until it is open" do
    daniel = coach_profiles(:daniel)
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    travel_to t("2026-12-12 08:45")
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang", capacity: 2, min_students: 2,
               title: "Clinic", rates: [ { students: 2, hourly_rate_cents: 6000 } ] }
    full = GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: Time.current).call
    %i[lisa marcus sarah_koh].each { give_card(users(_1)) }
    with_payments do |fake|
      %i[marcus sarah_koh].each { GroupClasses::Join.new(full, users(_1), now: Time.current, myself: true).call }
      headers = auth(:lisa)
      web_sign_in
      post "/api/v1/student/group_classes/#{full.shared_code}/wait", params: { myself: true, way: "tell" }, headers: headers, as: :json
      assert_response :ok
      pause = close(cards_stopped: true)
      GroupClasses::Leave.new(full, users(:marcus), learner_id: learners(:marcus).id, scope: "this_class", now: Time.current).call
      held = fake.held.size
      way = { learner_id: GroupClassWait.sole.learner_id, way: "automatic" }
      post "/api/v1/student/group_classes/#{full.shared_code}/wait_way", params: way, headers: headers, as: :json
      assert_response :ok
      post "/g/#{full.shared_code}/wait_way", params: way
      GiveClassPlacesJob.perform_now
      assert_equal [ 1, held, "waiting", "automatic" ], [ full.reload.joined, fake.held.size, *GroupClassWait.sole.then { [ _1.status, _1.way ] } ]
      assert_empty Notification.where(kind: %w[class_place_open class_place_given])

      pause.update!(ended_at: Time.current)
      GiveClassPlacesJob.perform_now
      assert_equal [ 2, 1 ], [ full.reload.joined, CardPayment.where(payer: lisa, status: "held").count ]
    end
  end

  test "nobody makes an account, and people who have one still sign in unless that is shut too" do
    pause = close
    assert_no_difference "User.count" do
      google("new@gmail.com")
      assert_response :forbidden
      assert_equal({ "code" => "account_switched_off", "message" => Paused::LINE }, response.parsed_body["error"])
      google("new@gmail.com", path: "/auth/google")
      assert_equal Paused::LINE, response.parsed_body["error"]
    end
    headers = auth(:lisa)

    pause.update!(sign_in_shut: true)
    post "/api/v1/sessions", params: { email: lisa.email, password: "correct-horse" }, as: :json
    assert_response :forbidden
    assert_equal Paused::SIGN_IN_LINE, response.parsed_body.dig("error", "message")
    web_sign_in
    follow_redirect!
    assert_includes response.body, Paused::SIGN_IN_LINE

    # Someone signed in before stays in.
    get "/api/v1/student/home", headers: headers
    assert_response :ok
  end

  test "staff and the people they let in use HiCoach as usual" do
    close(sign_in_shut: true, let_in_emails: [ lisa.email ])
    with_payments do
      get "/home"
      assert_select ".web-closed", Paused::SIGN_IN_LINE
      web_sign_in
      get "/home"
      assert_select ".web-closed", count: 0
      post "/account/card/setup", as: :json
      assert_response :ok
    end

    StaffMember.create!(email: "new.colleague@hicoach.app")
    assert_difference("User.count") { google("new.colleague@hicoach.app", adult: true) }
    assert_response :created
  end

  test "the health check doesn't notice" do
    close(sign_in_shut: true, cards_stopped: true)
    get "/up"
    assert_response :ok
  end
end
