require "test_helper"

# Changing a lesson in the app (piece A4): cancelling, moving, answering Daniel's request to move, and taking a
# request back, with hicoach.app's words. Sat 12 Dec 2026, 8:45 am. Lisa pays for her daughter Chloe's Saturday
# lessons with Daniel: today at 11:00 am, Sat 19 Dec and Sat 2 Jan, each with 1 h of credit.
class StudentLessonChangesApiTest < ActionDispatch::IntegrationTest
  include ExampleMatching

  setup { travel_to t("2026-12-12 08:45") }

  def daniel = coach_profiles(:daniel)
  def today = lessons(:chloe_today)
  def dec_19 = lessons(:chloe_dec_19)

  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  def lesson_path(lesson, path = nil) = [ "/api/v1/student/lessons/#{lesson.id}", path ].compact.join("/")

  def ask(lesson, path = nil, params: {}, user: :lisa)
    get lesson_path(lesson, path), params: params, headers: auth(user)
    response.parsed_body
  end

  def send_it(lesson, path, params: {}, user: :lisa)
    post lesson_path(lesson, path), params: params, headers: auth(user), as: :json
    response.parsed_body
  end

  def assert_refused(status, code)
    assert_response status
    assert_equal code, response.parsed_body.dig("error", "code")
    assert response.parsed_body.dig("error", "message").present?
  end

  def daniel_proposes(*times, lesson: today)
    Reschedules::Propose.new(daniel, lesson, times: times, scope: "this_lesson", until_on: nil, now: Time.current).call
  end

  # Lisa's own lesson, which Daniel hasn't answered.
  def lisa_asks
    lisa = Learner.find_by(user: users(:lisa)) || Learner.create!(name: "Lisa Moh", user: users(:lisa))
    Lesson.create!(coach_profile: daniel, sport: sports(:tennis), learner: lisa, payer: users(:lisa), status: "waiting_for_coach",
                   created_via: "student_booking", rate_cents: 8000, cancellation_window_hours: 24,
                   starts_at: t("2026-12-16 19:30"), ends_at: t("2026-12-16 20:30"))
  end

  def tom_headers
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse")
    ParentLinks.accept(ParentLinks.create(users(:lisa), learners(:chloe), now: Time.current), tom, now: Time.current)
    post "/api/v1/sessions", params: { email: tom.email, password: "correct-horse" }, as: :json
    bearer(response.parsed_body.fetch("token"))
  end

  test "a lesson's screen says which changes are open now, with the website's words" do
    assert_equal({ "message" => "Message", "coach_page" => "Daniel's page", "move" => "Move lesson", "cancel" => "Cancel lesson", "take_back" => nil, "no_moves_line" => nil }, ask(dec_19)["buttons"])

    asked = lisa_asks
    assert_equal({ "message" => "Message", "coach_page" => "Daniel's page", "move" => nil, "cancel" => nil, "take_back" => "Take back request", "no_moves_line" => nil }, ask(asked)["buttons"])

    daniel.update!(reschedule_times_limit: 0)
    buttons = ask(dec_19)["buttons"]
    assert_nil buttons["move"]
    assert_equal Copy.no_reschedules(daniel), buttons["no_moves_line"]
  end

  test "Daniel's request to move shows with its new time, and Lisa accepts it once" do
    request = daniel_proposes(t("2026-12-13 09:00"))
    card = ask(today)["coach_request"]
    assert_equal [ request.id, "Daniel asks to move this lesson", "Decline" ], card.values_at("id", "title", "decline_label")
    assert_includes card["lines"], "New time: Sun 13 Dec, 9:00 am."
    assert_equal [ { "starts_at" => "2026-12-13T09:00:00+08:00", "shown" => "free", "free" => true, "label" => "Accept" } ], card["choices"]

    body = send_it(today, "requests/#{request.id}/accept", params: { starts_at: "2026-12-13T09:00:00+08:00" })
    assert_response :ok
    assert_equal "The lesson is now Sun 13 Dec, 9:00 am. Daniel has been told.", body["notice"]
    assert_equal "Sun 13 Dec, 9:00 am", body.dig("lesson", "when")
    assert_nil body.dig("lesson", "coach_request")
    assert_equal t("2026-12-13 09:00"), today.reload.starts_at

    assert_same_when_sent_again
    # Another time, or the other answer, is another choice.
    send_it(today, "requests/#{request.id}/accept", params: { starts_at: "2026-12-13T10:00:00+08:00" })
    assert_refused :conflict, "not_waiting"
    send_it(today, "requests/#{request.id}/decline")
    assert_refused :conflict, "not_waiting"
    assert_equal t("2026-12-13 09:00"), today.reload.starts_at
  end

  test "declining Daniel's request keeps the lesson; declined twice it answers the same, and accepting is then refused" do
    request = daniel_proposes(t("2026-12-13 09:00"))
    body = send_it(today, "requests/#{request.id}/decline")
    assert_response :ok
    assert_equal "The lesson stays on Sat 12 Dec, 11:00 am. Daniel has been told.", body["notice"]
    assert_equal "declined", request.reload.status

    assert_same_when_sent_again
    send_it(today, "requests/#{request.id}/accept")
    assert_refused :conflict, "not_waiting"
  end

  # The lesson of 19 Dec to Sun 13 Dec, 9:00 am: read at 8:45 am the day before, pressed at 9:05.
  test "a new time that can't be cancelled free since the card was read: nothing moves, the card says so, one more press moves" do
    request = daniel_proposes(t("2026-12-13 09:00"), t("2026-12-16 07:00"), lesson: dec_19)
    accept = "requests/#{request.id}/accept"
    sunday, wednesday = ask(dec_19)["coach_request"]["choices"].map { _1.slice("starts_at", "shown") }
    travel_to t("2026-12-12 09:05")

    send_it(dec_19, accept, params: sunday)
    assert_refused :conflict, "shown_changed"
    assert_equal "The new time can no longer be cancelled free, so nothing is moved yet. Check it and press again.", response.parsed_body.dig("error", "message")
    assert_equal [ t("2026-12-19 11:00"), "waiting" ], [ dec_19.reload.starts_at, request.reload.status ]

    card = ask(dec_19)["coach_request"]
    assert_includes card["lines"], "For a time less than 24 hours away: once you accept, you pay for the lesson even if you cancel."
    assert_equal wednesday, card["choices"].last.slice("starts_at", "shown"), "the other time is as it was"
    send_it(dec_19, accept, params: card["choices"].first.slice("starts_at", "shown"))
    assert_response :ok
    assert_equal t("2026-12-13 09:00"), dec_19.reload.starts_at
    assert_same_when_sent_again
  end

  test "an app that doesn't send what the card said accepts as before" do
    request = daniel_proposes(t("2026-12-13 09:00"), lesson: dec_19)
    travel_to t("2026-12-12 09:05")
    send_it(dec_19, "requests/#{request.id}/accept")
    assert_response :ok
    assert_equal t("2026-12-13 09:00"), dec_19.reload.starts_at
  end

  test "a request of several times needs one picked" do
    request = daniel_proposes(t("2026-12-13 09:00"), t("2026-12-16 07:00"))
    labels = ask(today)["coach_request"]["choices"].map { _1["label"] }
    assert_equal [ "Accept Sun 13 Dec, 9:00 am", "Accept Wed 16 Dec, 7:00 am" ], labels
    send_it(today, "requests/#{request.id}/accept")
    assert_refused :unprocessable_entity, "pick_a_time"
  end

  test "the cancel sheet asks what to cancel for a weekly lesson, then says the cost first" do
    sheet = ask(dec_19, "cancel")
    assert_response :ok
    assert_equal "Do you want to cancel just this lesson, or this and all future lessons?", sheet["scope_question"]
    assert_equal [ [ "this_lesson", "Just this lesson" ], [ "all_later", "This and all future lessons" ] ],
                 sheet["scope_choices"].map { _1.values_at("scope", "label") }
    assert_nil sheet["button"]

    sheet = ask(dec_19, "cancel", params: { scope: "this_lesson" })
    assert_matches_example "student_cancel.json", sheet
    assert_equal [ "Cancel Sat 19 Dec, 11:00 am?", [ "Nothing is charged. Your 1 h of credit comes back.", "Free to cancel until Fri 18 Dec, 11:00 am." ],
                   "Tell Daniel why (optional)", "Cancel lesson", "Keep the lesson" ],
                 sheet.values_at("question", "intro_lines", "note_label", "button", "keep_label")

    late = ask(today, "cancel", params: { scope: "this_lesson" })
    assert_equal "It's less than 24 hours before the lesson, so your 1 h of credit for the lesson is used and doesn't come back.",
                 late["intro_lines"].first

    all = ask(dec_19, "cancel", params: { scope: "all_later" })
    assert_equal "Cancel every lesson from Sat 19 Dec?", all["question"]
    assert_equal [ "Sat 19 Dec, 11:00 am", "Nothing is charged. Your 1 h of credit comes back.", false ], all["lines"].first.values_at("when", "cost", "charged")
  end

  test "a cancel that costs something else than the sheet said is refused, and the sheet read again says the new cost" do
    assert_equal "0-0-0-60-#{dec_19.starts_at.to_i}", ask(dec_19, "cancel", params: { scope: "this_lesson" })["shown_cost"]
    send_it(today, "cancel", params: { scope: "this_lesson", shown_cost: "0-0-0" })
    assert_refused :conflict, "cancel_cost_changed"
    assert_equal "confirmed", today.reload.status

    shown = ask(today, "cancel", params: { scope: "this_lesson" })["shown_cost"]
    send_it(today, "cancel", params: { scope: "this_lesson", shown_cost: shown })
    assert_response :ok
  end

  test "a lesson moved since isn't cancelled on its new day unseen, and one more press cancels it, also twice" do
    old = ask(dec_19, "cancel", params: { scope: "this_lesson" })["shown_cost"]
    moved = Reschedules::Propose.new(daniel, dec_19, times: [ t("2026-12-20 09:00") ], now: Time.current).call
    Reschedules::Answer.new(moved, by: users(:lisa), accept: true, now: Time.current, starts_at: t("2026-12-20 09:00")).call

    send_it(dec_19, "cancel", params: { scope: "this_lesson", shown_cost: old })
    assert_refused :conflict, "cancel_cost_changed"
    assert_equal "This lesson was moved to Sun 20 Dec, 9:00 am, so nothing is cancelled yet. Check it and press again.",
                 response.parsed_body["error"]["message"]
    assert_equal "confirmed", dec_19.reload.status

    now = ask(dec_19, "cancel", params: { scope: "this_lesson" })
    assert_equal "Cancel Sun 20 Dec, 9:00 am?", now["question"]
    2.times do
      send_it(dec_19, "cancel", params: { scope: "this_lesson", shown_cost: now["shown_cost"] })
      assert_response :ok
    end
  end

  test "asking to move a lesson that was moved since: nothing is asked, and one more press asks" do
    ask_to_move = ->(sheet) { send_it(dec_19, "move", params: { times: [ "2026-12-21T09:00:00+08:00" ], scope: "this_lesson", shown: sheet["shown"] }.compact) }
    old = ask(dec_19, "move", params: { scope: "this_lesson" })
    dec_19.update!(starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"))

    ask_to_move.(old)
    assert_refused :conflict, "shown_changed"
    assert_equal "This lesson was moved to Sun 20 Dec, 9:00 am, so your request isn't sent yet. Check it and press again.",
                 response.parsed_body["error"]["message"]
    assert_empty dec_19.reschedule_requests

    now = ask(dec_19, "move", params: { scope: "this_lesson" })
    2.times do
      ask_to_move.(now)
      assert_response :ok
    end
    assert_equal 1, dec_19.reschedule_requests.count
  end

  test "a sheet opened before the lesson's time was sent along still cancels at the cost it said" do
    send_it(dec_19, "cancel", params: { scope: "this_lesson", shown_cost: "0-0-0" })
    assert_response :ok
  end

  test "cancelling a lesson paid with credit in good time says the credit goes back, before and after" do
    CreditBatch.create!(payer: users(:lisa), coach_profile: daniel, sport: sports(:tennis), source: "moved", minutes: 60,
                        added_at: Time.current, expires_on: Date.new(2026, 12, 20))
    lesson = create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-17 09:00"), ends_at: t("2026-12-17 10:00"))
    assert_equal 60, lesson.reload.reserved_credit_minutes
    get lesson_path(lesson, "cancel"), params: { scope: "this_lesson" }, headers: tom_headers
    assert_equal "Nothing is charged. Lisa's 1 h of credit comes back.", response.parsed_body["intro_lines"].first
    assert_equal "Nothing is charged. Your 1 h of credit comes back, and still expires on 20 Dec.", ask(lesson, "cancel")["intro_lines"].first

    body = send_it(lesson, "cancel")
    assert_response :ok
    assert_includes body.dig("lesson", "lines"),
                    "You cancelled this lesson on Sat 12 Dec. Nothing is charged. 1 credit refunded, 1 left."
    assert_equal 60, CreditBatch.sole.left_minutes
  end

  test "credit that can't be booked with again isn't said to go back" do
    batch = CreditBatch.create!(payer: users(:lisa), coach_profile: daniel, sport: sports(:tennis), source: "moved", minutes: 60,
                                added_at: Time.current, expires_on: Date.new(2026, 12, 20))
    lesson = create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-17 09:00"), ends_at: t("2026-12-17 10:00"))
    batch.update!(expires_on: Date.new(2026, 12, 11))
    assert_equal "Nothing is charged, but your 1 h of credit for the lesson doesn't come back: it expired on 11 Dec.",
                 ask(lesson, "cancel")["intro_lines"].first
    assert_includes send_it(lesson, "cancel").dig("lesson", "lines"),
                    "You cancelled this lesson on Sat 12 Dec. Nothing is charged. Your 1 h of credit for the lesson doesn't come back: it expired on 11 Dec."
  end

  test "credit whose package payment the bank has taken back isn't said to go back" do
    package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    purchase = Packages::Buy.new(PackageLink.create!(coach_profile: daniel, package: package), users(:lisa), now: Time.current).call
    lesson = create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-17 09:00"), ends_at: t("2026-12-17 10:00"))
    assert_equal "Nothing is charged. Your 1 h of credit comes back, and still expires on 11 Dec 2027.", ask(lesson, "cancel")["intro_lines"].first
    CardDispute.create!(package_purchase: purchase, airwallex_id: "dst_1", stage: "CHARGEBACK", status: "REQUIRES_RESPONSE",
                        amount_cents: 95_500, opened_at: Time.current)
    assert_equal "Nothing is charged.", ask(lesson, "cancel")["intro_lines"].first
  end

  # Packages::Chargeback takes no credit for a dispute of part of the payment: staff settle it by hand.
  test "credit whose package payment the bank has taken back in part comes back, and is said to before and after" do
    package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    purchase = Packages::Buy.new(PackageLink.create!(coach_profile: daniel, package: package), users(:lisa), now: Time.current).call
    purchase.update!(charged_cents: 95_500)
    lesson = create_confirmed(learner: :chloe, payer: users(:lisa), starts_at: t("2026-12-17 09:00"), ends_at: t("2026-12-17 10:00"))
    CardDispute.create!(package_purchase: purchase, airwallex_id: "dst_1", stage: "CHARGEBACK", status: "REQUIRES_RESPONSE",
                        amount_cents: 20_000, opened_at: Time.current)
    assert_equal "Nothing is charged. Your 1 h of credit comes back, and still expires on 11 Dec 2027.", ask(lesson, "cancel")["intro_lines"].first
    assert_includes send_it(lesson, "cancel").dig("lesson", "lines"),
                    "You cancelled this lesson on Sat 12 Dec. Nothing is charged. 1 credit refunded, 10 left."
    assert_equal 600, purchase.credit_batch.reload.left_minutes
  end

  test "cancelling says when the credit that came back went to a lesson already booked, to the one who pays only" do
    lisa = users(:lisa)
    paid_by_credit = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-17 09:00"), ends_at: t("2026-12-17 10:00"))
    on_card = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-18 09:00"), ends_at: t("2026-12-18 10:00"))
    CreditBatch.where(payer: lisa).destroy_all
    CreditBatch.create!(payer: lisa, coach_profile: daniel, sport: sports(:tennis), source: "package", minutes: 60,
                        added_at: Time.current, expires_on: Date.new(2027, 12, 1))
    Credits::Settle.new(paid_by_credit, now: Time.current).call
    said = send_it(paid_by_credit, "cancel")["notice"]
    assert_equal 60, on_card.reload.reserved_credit_minutes
    assert_equal "The lesson is cancelled. Daniel has been told. 1 h of the credit that came back now pays for your coming lessons, " \
                 "in place of your card.", said
    assert_equal "The lesson is cancelled. Daniel has been told.",
                 Student::CancelPage.done_notice([ paid_by_credit ], "Daniel", scope: "this_lesson", user: users(:priya), now: Time.current)
  end

  # One lesson's hour goes to Sat 2 Jan, which the card would have paid for. Cancelling the weekly lessons frees two hours.
  { "this_lesson" => [ 0, "1 h" ], "all_later" => [ 90, "1 h 30 min" ] }.each do |scope, (reserved, moved)|
    test "when the coach cancels #{scope}, the notice says how much of the credit went to a lesson already booked" do
      lisa = users(:lisa)
      on_card = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2027-01-08 09:00"), ends_at: t("2027-01-08 10:30"))
      CreditBatch.where(payer: lisa).destroy_all
      Lesson.where(payer: lisa).update_all(reserved_credit_minutes: 0)
      CreditBatch.create!(payer: lisa, coach_profile: daniel, sport: sports(:tennis), source: "package", minutes: 120,
                          added_at: Time.current, expires_on: Date.new(2027, 12, 1))
      [ today, dec_19 ].each { Credits::Settle.new(_1.reload, now: Time.current).call }
      Lessons::CancelByCoach.new(daniel, today, reason: "other", scope: scope, now: Time.current).call
      assert_equal reserved, on_card.reload.reserved_credit_minutes
      said = Notification.where(kind: "lesson_cancelled_by_coach").sole.body
      assert said.end_with?(" #{moved} of the credit that came back now pays for your coming lessons, in place of your card."), said
    end
  end

  test "cancelling says it is done and shows the cancelled lesson; sending it again changes nothing" do
    body = send_it(dec_19, "cancel", params: { scope: "this_lesson", note: "School camp" })
    assert_response :ok
    assert_equal "The lesson is cancelled. Daniel has been told.", body["notice"]
    assert_equal "Cancelled", body.dig("lesson", "status")
    assert_equal 1, Cancellation.where(lesson: dec_19).count

    assert_equal body["notice"], send_it(dec_19, "cancel", params: { scope: "this_lesson" })["notice"]
    assert_equal 1, Cancellation.where(lesson: dec_19).count
    ask(dec_19, "cancel")
    assert_refused :conflict, "not_cancellable"
  end

  test "a note with a NUL character is kept without it, and a note that isn't text is no note, on cancelling and moving" do
    send_it(dec_19, "move", params: { scope: "this_lesson", times: [ "2026-12-13T09:00:00+08:00" ], note: "Before\u0000 school" })
    assert_response :ok
    assert_equal "Before school", RescheduleRequest.find_by!(lesson: dec_19).student_note_for_coach

    send_it(lesson = lessons(:chloe_today), "move", params: { scope: "this_lesson", times: [ "2026-12-13T09:00:00+08:00" ], note: [ "a", "b" ] })
    assert_response :ok
    assert_nil RescheduleRequest.find_by!(lesson: lesson).student_note_for_coach

    send_it(dec_19, "cancel", params: { scope: "this_lesson", note: { "a" => "b" } })
    assert_response :ok
    assert_nil Cancellation.find_by!(lesson: dec_19).note
  end

  test "cancelling with a scope that isn't one is refused" do
    send_it(dec_19, "cancel", params: { scope: "every_tuesday" })
    assert_refused :unprocessable_entity, "invalid_scope"
  end

  test "the move sheet asks what to move, until when, then lists Daniel's free times" do
    sheet = ask(dec_19, "move")
    assert_response :ok
    assert_equal [ "this_lesson", "until", "all_later" ], sheet["scope_choices"].map { _1["scope"] }
    assert_empty sheet["days"]

    sheet = ask(dec_19, "move", params: { scope: "until" })
    assert_equal [ "Until when?", "Last lesson to move", "Continue" ], sheet.values_at("title", "until_label", "continue_label")
    assert sheet["until_choices"].any?
    assert_not_includes sheet["until_choices"].pluck("value"), "2026-12-26", "a skipped week"

    sheet = ask(dec_19, "move", params: { scope: "this_lesson" })
    assert_matches_example "student_move.json", sheet
    assert_equal [ "Move Sat 19 Dec, 11:00 am", false, "Ask Daniel", "Keep the lesson as it is" ],
                 sheet.values_at("title", "one_time", "button", "keep_label")
    assert_includes sheet["intro_lines"], "Pick one or more times that suit you. Daniel accepts one of them, or declines."
    # The days around the lesson show, with a button for the ones before and one for the ones after, as on hicoach.app.
    first = sheet.dig("fold", "first_shown")
    assert_equal [ "Thu 17 Dec", "Sat 19 Dec", "Sun 20 Dec" ], sheet["days"][first, 3].map { _1["label"] }
    assert_equal({ "first_shown" => first, "first_days" => 3, "earlier_label" => "Show #{first} earlier #{'day'.pluralize(first)}",
                   "later_label" => "Show #{sheet['days'].size - first - 3} more days", "more_label" => "Show #{sheet['days'].size - 3} more days",
                   "fewer_label" => "Show fewer days" }, sheet["fold"])
    values = sheet["days"].flat_map { |day| day["slots"].map { _1["value"] } }
    assert_includes values, "2026-12-13T09:00:00+08:00"
    assert_not_includes values, "2026-12-13T08:00:00+08:00"
    # On the hour and the half hour (spec, "The length of a booked lesson, 11 Dec 2026").
    assert_equal %w[2026-12-16T07:00:00+08:00 2026-12-16T07:30:00+08:00 2026-12-16T08:00:00+08:00],
                 sheet["days"].find { _1["label"] == "Wed 16 Dec" }["slots"].map { _1["value"] }.first(3)
  end

  test "with no free time the move sheet says so, with the button to Daniel's chat" do
    daniel.weekly_availabilities.delete_all
    sheet = ask(dec_19, "move", params: { scope: "this_lesson" })
    assert_response :ok
    assert_equal [ [], nil, nil, "Message Daniel", "daniel-reyes" ], sheet.values_at("days", "fold", "button", "message_label", "coach_slug")
    assert_match(/Message Daniel to find a time\.\z/, sheet["none_line"])
  end

  test "asking to move sends Daniel the request once; Lisa can take it back once" do
    body = send_it(dec_19, "move", params: { scope: "this_lesson", times: [ "2026-12-13T09:00:00+08:00" ], note: "School concert" })
    assert_response :ok
    assert_matches_example "student_lesson_change.json", body
    assert_equal "Daniel has your request. Until Daniel accepts, the lesson stays on Sat 19 Dec, 11:00 am.", body["notice"]
    request = RescheduleRequest.find_by!(lesson: dec_19, requested_by: users(:lisa))
    own = body.dig("lesson", "own_request")
    assert_equal [ request.id, "You asked to move this lesson", "Take back request" ], own.values_at("id", "title", "take_back_label")
    assert_nil body.dig("lesson", "buttons", "move")

    # The same request again (a double tap) answers as the first; another one is refused.
    again = send_it(dec_19, "move", params: { scope: "this_lesson", times: [ "2026-12-13T09:00:00+08:00" ], note: "School concert" })
    assert_equal body["notice"], again["notice"]
    send_it(dec_19, "move", params: { scope: "this_lesson", times: [ "2026-12-16T07:00:00+08:00" ] })
    assert_refused :conflict, "reschedule_waiting"
    assert_equal 1, RescheduleRequest.where(lesson: dec_19).count
    ask(dec_19, "move")
    assert_refused :conflict, "reschedule_waiting"

    body = send_it(dec_19, "requests/#{request.id}/take_back")
    assert_response :ok
    assert_equal "Your request is taken back. The lesson stays on Sat 19 Dec, 11:00 am.", body["notice"]
    assert_equal "withdrawn", request.reload.status
    assert_equal body["notice"], send_it(dec_19, "requests/#{request.id}/take_back")["notice"], "a second tap answers as the first"
  end

  test "a time that isn't offered, and a coach who takes no requests, are refused" do
    send_it(dec_19, "move", params: { scope: "this_lesson", times: [ "2026-12-13T08:00:00+08:00" ] })
    assert_refused :unprocessable_entity, "slot_not_offered"
    send_it(dec_19, "move", params: { scope: "this_lesson", times: [ "not a time" ] })
    assert_refused :unprocessable_entity, "slot_not_offered"

    daniel.update!(reschedule_times_limit: 0)
    ask(dec_19, "move")
    assert_refused :conflict, "no_reschedules"
    assert_equal 0, RescheduleRequest.where(lesson: dec_19).count
  end

  test "taking back a booking Daniel hasn't answered, once" do
    asked = lisa_asks
    body = send_it(asked, "take_back")
    assert_response :ok
    assert_equal "Your request is taken back.", body["notice"]
    assert_equal 1, body.to_json.scan("Nothing is charged").size, "the page under the notice says it"
    assert_equal "cancelled", asked.reload.status

    assert_equal body["notice"], send_it(asked, "take_back")["notice"], "a second tap answers as the first"
    assert_equal 1, Cancellation.where(lesson: asked).count
  end

  test "Daniel's request isn't Lisa's to take back, and her own isn't hers to accept" do
    request = daniel_proposes(t("2026-12-13 09:00"))
    send_it(today, "requests/#{request.id}/take_back")
    assert_refused :not_found, "not_found"
    own = Reschedules::Ask.new(users(:lisa), dec_19, times: [ t("2026-12-13 09:00") ], now: Time.current).call
    send_it(dec_19, "requests/#{own.id}/accept")
    assert_refused :not_found, "not_found"
    assert_equal "waiting", own.reload.status
  end

  test "Tom can cancel and move Chloe's lesson that Lisa booked" do
    headers = tom_headers
    get lesson_path(dec_19, "move"), params: { scope: "this_lesson" }, headers: headers
    assert_response :ok
    post lesson_path(dec_19, "move"), params: { scope: "this_lesson", times: [ "2026-12-13T09:00:00+08:00" ] }, headers: headers, as: :json
    assert_response :ok
    request = RescheduleRequest.find_by!(lesson: dec_19)
    post lesson_path(dec_19, "requests/#{request.id}/take_back"), headers: headers, as: :json
    assert_equal "Your request is taken back. The lesson stays on Sat 19 Dec, 11:00 am.", response.parsed_body["notice"]

    get lesson_path(dec_19, "cancel"), params: { scope: "this_lesson" }, headers: headers
    assert_response :ok
    post lesson_path(dec_19, "cancel"), params: { scope: "this_lesson" }, headers: headers, as: :json
    assert_response :ok
    assert_equal "cancelled", dec_19.reload.status
  end

  test "a stranger and the coach don't find Lisa's lesson" do
    request = daniel_proposes(t("2026-12-13 09:00"))
    %i[marcus daniel].each do |user|
      headers = auth(user)
      [ [ :get, "cancel" ], [ :post, "cancel" ], [ :get, "move" ], [ :post, "move" ], [ :post, "take_back" ],
        [ :post, "requests/#{request.id}/accept" ], [ :post, "requests/#{request.id}/decline" ],
        [ :post, "requests/#{request.id}/take_back" ] ].each do |verb, path|
        send(verb, lesson_path(today, path), params: { scope: "this_lesson" }, headers: headers)
        assert_refused :not_found, "not_found"
      end
    end
    assert_equal [ "confirmed", "waiting" ], [ today.reload.status, request.reload.status ]
  end

  test "every address needs a sign-in" do
    get lesson_path(today, "cancel")
    assert_response :unauthorized
    get lesson_path(today, "move")
    assert_response :unauthorized
    %w[cancel move take_back requests/x/accept requests/x/decline requests/x/take_back].each do |path|
      post lesson_path(today, path)
      assert_response :unauthorized, path
    end
  end
end
