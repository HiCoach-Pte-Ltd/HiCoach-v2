require "test_helper"

# Three stories about a booked lesson changing, each from a fresh lesson, across the sides people use
# (Daniel's coach app, Lisa's pages on hicoach.app and the student API). Each step checks what that
# person sees or is sent; the phones' notices go to Push::Fake, so nothing leaves the test.
#
# 1. Lisa cancels inside Daniel's 24-hour window: she sees the cost first, is charged, and Daniel is paid.
# 2. Daniel proposes a new time and Lisa answers; the lesson and the card hold follow the answer.
# 3. Daniel cancels for the weather before the lesson: Lisa is charged and given the hour back as credit.
#
# Money is never worked out here: what is charged and what Daniel earns come from Fees and the lesson's
# own price.
class CancelMoveRainStoryTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  PAGE = "/daniel-reyes".freeze
  WED_9AM = "2026-12-16T09:00:00+08:00".freeze

  def daniel = coach_profiles(:daniel)
  def lisa = users(:lisa)

  # Daniel teaches tennis at S$80 an hour, and Chloe (Lisa's daughter) is already his student.
  setup do
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: daniel, payer: lisa, learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
  end

  def notices(headers)
    get "/api/v1/notifications", headers: headers
    assert_response :ok
    response.parsed_body["notifications"].map { _1.values_at("title", "body", "side") }
  end

  # What the phones of one person were sent: [title, words, app address].
  def pushed(fake, user)
    fake.sent.select { _1.first.user == user }.map { _1.last.then { |m| [ m.title, m.body, m.address ] } }
  end

  def wallet(headers)
    get "/api/v1/coach/wallet", headers: headers
    assert_response :ok
    response.parsed_body
  end

  # The holds Airwallex has had on Lisa's card (held, charged or let go), by intent id.
  def holds_on(fake, consent_id)
    (fake.held.map(&:first) + fake.captured.map(&:first) + fake.released).uniq.select { fake.intent(_1).consent_id == consent_id }
  end

  # The sentences on the page just fetched, so a failed check shows what the page said and not its whole HTML.
  def sentences = css_select("main p").map { _1.text.squish }

  def sign_in_lisa(return_to: "/home")
    post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: return_to }
    assert_redirected_to return_to
  end

  # The start of every story: on Sat 12 Dec, Lisa books Chloe for Wed 16 Dec, 9 to 10 am (S$80) from Daniel's
  # page with a new card, and Daniel accepts in the coach app. Leaves Lisa signed in on hicoach.app.
  # Returns the lesson and the id of Lisa's saved card.
  def book_and_accept(fake, daniel_headers)
    lesson = lisa_card = nil
    travel_to(t("2026-12-12 08:45")) do
      sign_in_lisa(return_to: PAGE)
      get "/account/card?return_to=#{PAGE}"
      post "/account/card/setup", as: :json
      intent = response.parsed_body.fetch("intent_id")
      lisa_card = fake.complete_setup(intent)
      post "/account/card", params: { intent_id: intent }, as: :json
      assert_response :ok

      perform_enqueued_jobs do
        post "#{PAGE}/book", params: { length: "60", times: [ WED_9AM ], learner_id: learners(:chloe).id }
      end
      assert_match %r{/home/lessons/\h{8}(-\h{4}){3}-\h{12}\z}, response.location, "booking didn't open the lesson's page"
      lesson = Lesson.find(response.location[/\h{8}(-\h{4}){3}-\h{12}\z/])
    end
    travel_to(t("2026-12-12 09:10")) do
      perform_enqueued_jobs { post "/api/v1/coach/bookings/#{lesson.id}/accept", headers: daniel_headers }
      assert_response :ok, "Daniel couldn't accept: #{response.body}"
    end
    assert_equal 8000, lesson.price_cents, "an hour at Daniel's S$80 rate"
    [ lesson, lisa_card ]
  end

  test "Lisa cancels late: she sees the cost, is charged, and Daniel is told and paid" do
    with_payments do |fake|
      with_push do |push|
        give_phone(users(:daniel))
        give_phone(lisa)
        daniel_headers = auth(:daniel)
        lisa_headers = auth(:lisa)
        lesson, lisa_card = book_and_accept(fake, daniel_headers)
        charge_cents = lesson.fee.charge_cents(lesson.price_cents)
        receives_cents = lesson.fee.coach_receives_cents(lesson.price_cents)
        hold = holds_on(fake, lisa_card).sole
        assert_equal charge_cents, fake.intent(hold).amount_cents, "the lesson's price should be held on Lisa's card"
        push.sent.clear
        ActionMailer::Base.deliveries.clear

        # 1. Tue 15 Dec, 3 pm: 18 hours before the lesson, inside Daniel's 24-hour window. The cancel page
        # says what it costs before Lisa confirms.
        travel_to(t("2026-12-15 15:00")) do
          get "/home/lessons/#{lesson.id}/cancel"
          assert_response :ok
          assert_includes response.body, "Cancel Wed 16 Dec, 9:00 am?"
          assert_includes sentences, "It's less than 24 hours before the lesson, so you pay #{Copy.money(charge_cents)} and get no credit."
          assert_not_includes sentences, "Nothing is charged."

          perform_enqueued_jobs { post "/home/lessons/#{lesson.id}/cancel", params: { scope: "this_lesson", note: "Chloe has a fever" } }
          assert_redirected_to "/home/lessons/#{lesson.id}"
          follow_redirect!
          assert_includes sentences, "The lesson is cancelled. Daniel has been told."
          assert_includes sentences, "You cancelled this lesson on Tue 15 Dec. It was a late cancellation, so the lesson is charged."
          assert_includes css_select("dd").map(&:text), "Not charged yet", "the card is charged by the check that runs next, not by the page"
        end
        assert_empty fake.captured.select { _1.first == hold }, "Lisa's card was charged before the charging check ran"

        # 2. The jobs run as production schedules them (charges every 5 minutes from :01, holds from :02):
        # Lisa is charged once, from her one hold.
        travel_to(t("2026-12-15 15:01")) { CardChargesJob.perform_now }
        travel_to(t("2026-12-15 15:02")) { CardHoldsJob.perform_now }
        travel_to(t("2026-12-15 15:06")) { CardChargesJob.perform_now }
        assert_equal [ [ hold, charge_cents ] ], fake.captured.select { _1.first == hold }, "Lisa wasn't charged the lesson's price once"
        assert_equal [ hold ], holds_on(fake, lisa_card), "a second hold was placed on Lisa's card"

        # 3. Daniel is told: a phone notice and the notice in his list.
        travel_to(t("2026-12-15 15:07")) do
          told = [ "Lesson cancelled", "Lisa cancelled Chloe's lesson on Wed 16 Dec, 9:00 am. Counts as Lisa's late cancellation. You're paid for it once Lisa's payment goes through." ]
          assert_equal [ told + [ "/lessons/#{lesson.id}" ] ], pushed(push, users(:daniel))
          assert_equal [ told + [ "coach" ] ], notices(daniel_headers).select { _1.first == "Lesson cancelled" }
        end

        travel_to(t("2026-12-15 15:10")) do
          get "/home/lessons/#{lesson.id}"
          assert_includes css_select("dd").map(&:text), "#{Copy.money(charge_cents)} charged to your card"
          get "/api/v1/student/lessons/#{lesson.id}", headers: lisa_headers
          assert_equal "Cancelled", response.parsed_body["status"]
          assert_includes response.parsed_body["rows"], { "label" => "Payment", "value" => "#{Copy.money(charge_cents)} charged to your card", "maps_url" => nil }

          get "/api/v1/coach/lessons/#{lesson.id}", headers: daniel_headers
          body = response.parsed_body
          assert_equal [ "cancelled", true ], body["lesson"].values_at("status", "late_cancellation")
          assert_equal "#{Copy.money(charge_cents)} charged to Lisa's card", body.dig("payment", "line")
          assert_equal [ "student", true, 24 ], body["cancellation"].values_at("reason", "inside_window", "window_hours")

          # 4. Daniel's wallet: the earning with its line, pending until 48 hours after the lesson's end.
          earnings = wallet(daniel_headers)
          row = earnings["earnings"].find { _1["title"] == "Late cancellation charge, Chloe" }
          assert row, "Daniel's wallet has no late cancellation line for Chloe: #{earnings["earnings"].first(3).pluck('title').inspect}"
          assert_equal [ receives_cents, "2026-12-15", "2026-12-18" ], row.values_at("amount_cents", "dated_on", "available_on")
          pending = earnings["pending"].find { _1["available_on"] == "2026-12-18" }
          assert_equal "#{Copy.money(receives_cents)} available from Fri 18 Dec", pending&.fetch("line")
        end

        # Cancelling does not run the lesson's own charge: the lesson is not charged again at its end time.
        travel_to(t("2026-12-16 10:01")) { CardChargesJob.perform_now }
        assert_equal 1, fake.captured.count { _1.first == hold }, "Lisa was charged again when the lesson's time passed"

        # The lesson would have ended at 10 am on Wed 16 Dec, so the money is Daniel's to withdraw 48 hours later.
        before = travel_to(t("2026-12-18 09:59")) { wallet(daniel_headers) }
        assert before["pending"].any? { _1["available_on"] == "2026-12-18" }, "Daniel's money stopped pending before 48 hours"
        after = travel_to(t("2026-12-18 10:01")) { wallet(daniel_headers) }
        assert_equal receives_cents, after["available_cents"] - before["available_cents"]
        assert_nil after["pending"].find { _1["available_on"] == "2026-12-18" }
        assert_empty ActionMailer::Base.deliveries, "a late cancellation sent an email (spec: Channels, 9 Dec 2026)"
      end
    end
  end

  test "Daniel moves the lesson, Lisa is told and accepts, and both sides show the new time" do
    with_payments do |fake|
      with_push do |push|
        give_phone(users(:daniel))
        give_phone(lisa)
        daniel_headers = auth(:daniel)
        lisa_headers = auth(:lisa)
        lesson, lisa_card = book_and_accept(fake, daniel_headers)
        charge_cents = lesson.fee.charge_cents(lesson.price_cents)
        hold = holds_on(fake, lisa_card).sole
        push.sent.clear
        ActionMailer::Base.deliveries.clear
        request_id = nil

        # 1. Sun 13 Dec, 10 am: Daniel asks to move Wed 16 Dec, 9 am to Thu 17 Dec, 5 pm, a time his picker offers.
        travel_to(t("2026-12-13 10:00")) do
          get "/api/v1/coach/lessons/#{lesson.id}/reschedule_options", headers: daniel_headers
          free = response.parsed_body["days"].flat_map { |day| day["slots"].select { _1["state"] == "free" }.pluck("starts_at") }
          assert_includes free, "2026-12-17T17:00:00+08:00", "Daniel's picker doesn't offer Thu 17 Dec, 5 pm"

          # The email waits to see whether her phone took the notice (Emails::Moved), so it runs last.
          perform_enqueued_jobs(except: UrgentEmailJob) do
            post "/api/v1/coach/lessons/#{lesson.id}/reschedule_requests", headers: daniel_headers, as: :json,
                                                                           params: { starts_at: "2026-12-17T17:00:00+08:00" }
          end
          perform_enqueued_jobs(only: UrgentEmailJob)
          assert_response :created, "Daniel couldn't ask to move the lesson: #{response.body}"
          request_id = response.parsed_body.dig("reschedule", "id")
          assert_equal [ "coach", "waiting" ], response.parsed_body["reschedule"].values_at("requested_by", "status")
          assert_includes response.parsed_body.dig("reschedule", "lines"), "Wed 16 Dec, 9:00 am stands until Lisa answers."
        end

        # 2. Lisa is told: a phone notice and the notice in her list. Nobody else is.
        travel_to(t("2026-12-13 10:05")) do
          told = [ "Daniel asked to move a lesson", "Daniel asked to move Chloe's lesson on Wed 16 Dec, 9:00 am to Thu 17 Dec, 5:00 pm." ]
          assert_equal [ told + [ "/my/lessons/#{lesson.id}" ] ], pushed(push, lisa)
          assert_equal [], pushed(push, users(:daniel))
          assert_includes notices(lisa_headers), told + [ "student" ]

          # 3. Lisa sees the proposal on her lesson's page and in the app's student API. The lesson is still at its old time.
          get "/home/lessons/#{lesson.id}"
          assert_response :ok
          assert_includes css_select("h2").map(&:text), "Daniel asks to move this lesson"
          assert_includes sentences, "New time: Thu 17 Dec, 5:00 pm."
          assert_includes sentences, "Moving a lesson is free."
          assert_select "form[action=?] button", "/home/lessons/#{lesson.id}/requests/#{request_id}/accept", "Accept"
          get "/api/v1/student/lessons/#{lesson.id}", headers: lisa_headers
          assert_equal [ "Wed 16 Dec, 9:00 am", "Daniel asks to move this lesson", [ "2026-12-17T17:00:00+08:00" ] ],
                       [ response.parsed_body["when"], response.parsed_body.dig("coach_request", "title"),
                         response.parsed_body.dig("coach_request", "choices").pluck("starts_at") ]
        end

        # 4. Lisa accepts on hicoach.app. A second answer, from either place, changes nothing.
        travel_to(t("2026-12-13 10:30")) do
          perform_enqueued_jobs { post "/home/lessons/#{lesson.id}/requests/#{request_id}/accept" }
          assert_redirected_to "/home/lessons/#{lesson.id}"
          follow_redirect!
          assert_equal "Thu 17 Dec, 5:00 pm", css_select("h1").first.text.squish
          assert_not_includes css_select("h2").map(&:text), "Daniel asks to move this lesson"

          perform_enqueued_jobs { post "/home/lessons/#{lesson.id}/requests/#{request_id}/accept" }
          assert_redirected_to "/home/lessons/#{lesson.id}"
          follow_redirect!
          # Accepting twice reads as the first time, from either place; declining after that is refused. Nothing changes.
          assert_empty css_select("[role=alert]")
          assert_includes response.body, "The lesson is now Thu 17 Dec, 5:00 pm. Daniel has been told."
          perform_enqueued_jobs { post "/api/v1/student/lessons/#{lesson.id}/requests/#{request_id}/accept", headers: lisa_headers }
          assert_response :ok, "accepting twice was refused"
          perform_enqueued_jobs { post "/api/v1/student/lessons/#{lesson.id}/requests/#{request_id}/decline", headers: lisa_headers }
          assert_response :conflict, "another answer wasn't refused"
          assert_equal "That request isn't waiting for an answer any more.", response.parsed_body.dig("error", "message")
        end

        # 5. Daniel is told once, in his phone and his list; the second answers added nothing.
        travel_to(t("2026-12-13 10:35")) do
          moved = [ "Lesson moved to Thu 17 Dec", "Lisa accepted the new time for the lesson with Chloe: Thu 17 Dec, 5:00 pm." ]
          assert_equal [ moved + [ "/lessons/#{lesson.id}" ] ], pushed(push, users(:daniel))
          assert_equal [ moved + [ "coach" ] ], notices(daniel_headers).select { _1.first == "Lesson moved to Thu 17 Dec" }
        end

        # 6. Both sides now show the new time, and neither shows a request waiting.
        travel_to(t("2026-12-13 10:40")) do
          get "/api/v1/student/lessons/#{lesson.id}", headers: lisa_headers
          assert_equal [ "Booked", "Thu 17 Dec, 5:00 pm", nil ], response.parsed_body.values_at("status", "when", "coach_request")

          get "/api/v1/coach/schedule", headers: daniel_headers
          row = response.parsed_body["lessons"].find { _1["id"] == lesson.id }
          assert row, "Daniel's schedule doesn't show Chloe's lesson"
          assert_equal [ "confirmed", "2026-12-17T17:00:00+08:00" ], row.values_at("status", "starts_at")
          get "/api/v1/coach/lessons/#{lesson.id}", headers: daniel_headers
          assert_equal [ "2026-12-17T17:00:00+08:00", "2026-12-16T09:00:00+08:00" ],
                       [ response.parsed_body.dig("lesson", "starts_at"), response.parsed_body["original_starts_at"] ]
        end

        # 7. The card hold moves with the lesson (spec, Rescheduling 8): it is the same one hold, not taken at the
        # old end time, and taken once at the new one.
        travel_to(t("2026-12-13 10:42")) { CardHoldsJob.perform_now }
        assert_equal [ hold ], holds_on(fake, lisa_card), "moving the lesson placed a second hold on Lisa's card"
        travel_to(t("2026-12-16 10:01")) { CardChargesJob.perform_now }
        assert_empty fake.captured.select { _1.first == hold }, "Lisa was charged at the lesson's old end time"
        travel_to(t("2026-12-17 18:01")) { CardChargesJob.perform_now }
        travel_to(t("2026-12-17 18:06")) { CardChargesJob.perform_now }
        assert_equal [ [ hold, charge_cents ] ], fake.captured.select { _1.first == hold }, "Lisa wasn't charged once at the new end time"
        assert_empty ActionMailer::Base.deliveries, "moving a lesson, which her phone was told of, sent an email (spec: Channels)"
      end
    end
  end

  test "Daniel cancels for the weather before the lesson: Lisa is charged and given the hour back as credit" do
    with_payments do |fake|
      with_push do |push|
        give_phone(users(:daniel))
        give_phone(lisa)
        daniel_headers = auth(:daniel)
        lisa_headers = auth(:lisa)
        lesson, lisa_card = book_and_accept(fake, daniel_headers)
        charge_cents = lesson.fee.charge_cents(lesson.price_cents)
        receives_cents = lesson.fee.coach_receives_cents(lesson.price_cents)
        hold = holds_on(fake, lisa_card).sole
        push.sent.clear
        ActionMailer::Base.deliveries.clear

        # 1. More than 2 hours before the start, the coach can't cancel for weather yet (spec, 7 Dec 2026).
        travel_to(t("2026-12-16 06:50")) do
          post "/api/v1/coach/lessons/#{lesson.id}/cancellation", params: { reason: "weather" }, headers: daniel_headers, as: :json
          assert_response :unprocessable_entity
          assert_equal "A lesson can be cancelled for weather from 2 hours before it starts.", response.parsed_body.dig("error", "message")
          assert_equal "confirmed", lesson.reload.status
        end

        # 2. Wed 16 Dec, 7:30 am: 1.5 hours before. Daniel's sheet says what happens to Lisa, and he cancels.
        points_before = PenaltyPoint.where(coach_profile: daniel).count
        travel_to(t("2026-12-16 07:30")) do
          get "/api/v1/coach/lessons/#{lesson.id}/cancellation_preview", params: { reason: "weather" }, headers: daniel_headers
          assert_response :ok
          assert_equal "Lisa is charged #{Copy.money(charge_cents)} and gets 1 h of credit for this weather cancellation.",
                       response.parsed_body["outcome"].first

          perform_enqueued_jobs { post "/api/v1/coach/lessons/#{lesson.id}/cancellation", params: { reason: "weather" }, headers: daniel_headers, as: :json }
          assert_response :ok, "Daniel couldn't cancel for weather: #{response.body}"
          assert_equal "cancelled", response.parsed_body.dig("lesson", "status")
          assert_equal points_before, PenaltyPoint.where(coach_profile: daniel).count, "a weather cancellation gave Daniel a penalty point"
        end
        assert_empty fake.captured.select { _1.first == hold }, "Lisa's card was charged before the charging check ran"

        # 3. The jobs run as production schedules them; Lisa's card is charged once, from the one hold.
        travel_to(t("2026-12-16 07:31")) { CardChargesJob.perform_now }
        travel_to(t("2026-12-16 07:32")) { CardHoldsJob.perform_now }
        travel_to(t("2026-12-16 07:36")) { CardChargesJob.perform_now }
        assert_equal [ [ hold, charge_cents ] ], fake.captured.select { _1.first == hold }, "Lisa wasn't charged the lesson's price once"
        assert_equal [ hold ], holds_on(fake, lisa_card), "a second hold was placed on Lisa's card"

        # 4. Lisa is told, in her phone and her list, what it means for her card and credit.
        travel_to(t("2026-12-16 07:37")) do
          told = [ "Chloe's lesson on Wed 16 Dec is cancelled",
                   "Daniel cancelled Chloe's lesson on Wed 16 Dec, 9:00 am for the weather. S$80 is charged to your card. 1 credit refunded, 1 left for booked or new lessons with Daniel." ]
          assert_equal [ told + [ "/my/lessons/#{lesson.id}" ] ], pushed(push, lisa)
          assert_equal [ told + [ "student" ] ], notices(lisa_headers).select { _1.first == told.first }
        end

        # 5. What Lisa sees: the lesson cancelled for weather, charged, with the hour back as credit.
        travel_to(t("2026-12-16 07:40")) do
          sentence = "Daniel cancelled this lesson for the weather on Wed 16 Dec. S$80 was charged to your card. 1 credit refunded, 1 left for booked or new lessons with Daniel."
          get "/home/lessons/#{lesson.id}"
          assert_includes sentences, sentence
          assert_includes css_select("dd").map(&:text), "#{Copy.money(charge_cents)} charged to your card, 1 credit refunded, 1 left"
          get "/api/v1/student/lessons/#{lesson.id}", headers: lisa_headers
          assert_equal [ "Cancelled", [ sentence ] ], response.parsed_body.values_at("status", "lines")
          get "/api/v1/student/home", headers: lisa_headers
          credit = response.parsed_body["coaches"].find { _1["slug"] == "daniel-reyes" }["credit_lines"]
          batch = CreditBatch.find_by!(payer: lisa, coach_profile: daniel)
          assert_equal [ "1 h of credit until #{Credits.expiry_day(batch.expires_on, Time.current)}" ], credit,
                       "Lisa's home doesn't show the hour of credit"

          # 6. What Daniel sees: the lesson cancelled for weather, and his wallet's line, pending 48 hours.
          get "/api/v1/coach/lessons/#{lesson.id}", headers: daniel_headers
          assert_equal [ "weather", "#{Copy.money(charge_cents)} charged to Lisa's card, 1 credit refunded, 1 left" ],
                       [ response.parsed_body.dig("cancellation", "reason"), response.parsed_body.dig("payment", "line") ]
          row = wallet(daniel_headers)["earnings"].find { _1["title"] == "Weather cancellation, Chloe" }
          assert row, "Daniel's wallet has no weather cancellation line for Chloe"
          assert_equal [ receives_cents, "2026-12-16", "2026-12-18" ], row.values_at("amount_cents", "dated_on", "available_on")
        end

        # Her card is not charged again at the lesson's time.
        travel_to(t("2026-12-16 10:01")) { CardChargesJob.perform_now }
        assert_equal 1, fake.captured.count { _1.first == hold }, "Lisa was charged again when the lesson's time passed"
        # Lisa has no phone, so one email tells her too (Joshua, 23 Dec 2026).
        mail = ActionMailer::Base.deliveries.sole
        assert_equal [ [ lisa.email ], "Chloe's lesson on Wed 16 Dec is cancelled" ], [ mail.to, mail.subject ]
        assert_match(/S\$80 is charged to your card/, mail.text_part.body.to_s)
      end
    end
  end
end
