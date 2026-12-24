require "test_helper"

# The whole story, across the sides people use: Lisa books a lesson for Chloe from Daniel's booking
# page on hicoach.app, Daniel is told and accepts in the coach app, and Lisa is told that it is booked.
# Each step checks what that person sees or is sent. The phones' notices go to Push::Fake, so nothing
# leaves the test.
#
# Money is never worked out here: what is held and what Daniel earns come from Fees and the lesson's
# own price.
class BookingAcceptStoryTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  PAGE = "/daniel-reyes".freeze

  def daniel = coach_profiles(:daniel)
  def lisa = users(:lisa)

  # Daniel teaches tennis at S$80 an hour, and Chloe (Lisa's daughter) is already his student.
  setup do
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: daniel, payer: lisa, learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
  end

  # The notices in a person's list (title and words, newest first), as their app shows them.
  def notices(headers)
    get "/api/v1/notifications", headers: headers
    assert_response :ok
    response.parsed_body["notifications"].map { _1.values_at("title", "body", "side") }
  end

  # What the phones of one person were sent: [title, words, app address].
  def pushed(fake, user)
    fake.sent.select { _1.first.user == user }.map { _1.last.then { |m| [ m.title, m.body, m.address ] } }
  end

  test "Lisa books Chloe from Daniel's page, Daniel is told and accepts, and Lisa is told it is booked" do
    with_payments do |fake|
      with_push do |push|
        ActionMailer::Base.deliveries.clear
        daniel_headers = lisa_headers = nil
        lesson = nil
        lisa_card = nil

        # 1. Lisa signs in on hicoach.app, adds a card, and books
        # Wed 16 Dec, 9 to 10 am: an hour, at S$80.
        travel_to(t("2026-12-12 08:45")) do
          give_phone(users(:daniel))
          give_phone(lisa)
          daniel_headers = auth(:daniel)
          lisa_headers = auth(:lisa)
          post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: PAGE }
          assert_redirected_to PAGE
          get PAGE
          assert_includes response.body, "Book Daniel Reyes"
          assert_includes response.body, "Tennis · S$80 an hour"
          assert_includes response.body, "You add a card next."

          get "/account/card?return_to=#{PAGE}"
          post "/account/card/setup", as: :json
          intent = response.parsed_body.fetch("intent_id")
          lisa_card = fake.complete_setup(intent)
          post "/account/card", params: { intent_id: intent }, as: :json
          assert_response :ok

          get "#{PAGE}?length=60"
          assert_includes response.body, %(<p class="web-book-price">1 h, S$80</p>)
          assert_includes response.body, %(value="2026-12-16T09:00:00+08:00"), "Daniel has no free 9 am on Wed 16 Dec"

          perform_enqueued_jobs do
            post "#{PAGE}/book", params: { length: "60", times: [ "2026-12-16T09:00:00+08:00" ], learner_id: learners(:chloe).id }
          end
          assert_match %r{\A\S*/home/lessons/\h{8}(-\h{4}){3}-\h{12}\z}, response.location, "booking didn't open the lesson's page"
          lesson = Lesson.find(response.location[/\h{8}(-\h{4}){3}-\h{12}\z/])
          follow_redirect!
          assert_includes response.body, "Waiting for Daniel"
          assert_includes response.body, "Wed 16 Dec, 9:00 am"
          assert_includes response.body, "Waiting for Daniel"
          assert_includes response.body, "If someone else is confirmed for this time first, you&#39;ll be told and can pick another time."
          assert_not_includes response.body, "hasn&#39;t confirmed yet"
        end
        charge_cents = lesson.fee.charge_cents(lesson.price_cents)
        receives_cents = lesson.fee.coach_receives_cents(lesson.price_cents)
        assert_equal 8000, lesson.price_cents, "an hour at Daniel's S$80 rate"

        travel_to(t("2026-12-12 08:46")) do
          get "/home/lessons/#{lesson.id}"
          assert_includes response.body, "#{Copy.money(charge_cents)} is held on your card, not taken."
        end
        # The hold is at Airwallex, so the fake gateway is asked what it holds on Lisa's card.
        held = fake.held.map(&:first).select { fake.intent(_1).consent_id == lisa_card }
        assert_equal [ charge_cents ], held.map { fake.intent(_1).amount_cents }, "Lisa's card should hold the lesson's price, once"

        # 2. Daniel is told: a phone notice, the notice in his list, and the request in his coach app.
        travel_to(t("2026-12-12 08:50")) do
          assert_equal [ [ "Booking request", "Lisa Moh asked for a lesson for Chloe on Wed 16 Dec, 9:00 am.", "/schedule?show=requests" ] ],
                       pushed(push, users(:daniel))
          assert_equal [ [ "Booking request", "Lisa Moh asked for a lesson for Chloe on Wed 16 Dec, 9:00 am.", "coach" ] ], notices(daniel_headers)

          get "/api/v1/coach/requests", headers: daniel_headers
          assert_response :ok
          request = response.parsed_body["requests"].find { _1.dig("lesson", "id") == lesson.id }
          assert request, "Daniel's requests list has no request from Lisa for Chloe"
          assert_equal [ "waiting_for_coach", "Chloe", "Lisa Moh", "2026-12-16T09:00:00+08:00" ],
                       request["lesson"].values_at("status", "learner_name", "payer_name", "starts_at")
          assert_equal "You earn #{Copy.money(receives_cents)}", request.dig("lesson", "money", "line")
          assert_equal [], request["also_requested_by"]
        end

        # 3. Daniel accepts in the coach app. A second accept, its first answer lost, is answered as the first, and nothing else happens.
        travel_to(t("2026-12-12 09:10")) do
          # The email waits to see whether her phone took the notice (Emails::Answered), so it runs last.
          perform_enqueued_jobs(except: UrgentEmailJob) { post "/api/v1/coach/bookings/#{lesson.id}/accept", headers: daniel_headers }
          assert_response :ok, "Daniel couldn't accept: #{response.body}"
          perform_enqueued_jobs(only: UrgentEmailJob)

          perform_enqueued_jobs { post "/api/v1/coach/bookings/#{lesson.id}/accept", headers: daniel_headers }
          assert_response :ok, "Daniel's second press was refused: #{response.body}"
          assert_not_includes response.parsed_body["requests"].map { _1.dig("lesson", "id") }, lesson.id
        end
        # Lisa's notice, push and hold below are checked after the second accept, so a duplicate would show.
        assert_equal [ charge_cents ], fake.held.map(&:first).select { fake.intent(_1).consent_id == lisa_card }.map { fake.intent(_1).amount_cents },
                     "a second accept placed a second hold on Lisa's card"

        # 4. Lisa is told: a phone notice, the notice in her list, her lesson page, and the app's student API.
        travel_to(t("2026-12-12 09:15")) do
          booked = [ "Chloe's lesson is booked", "Daniel accepted Chloe's lesson on Wed 16 Dec, 9:00 am." ]
          assert_equal [ booked + [ "/my/lessons/#{lesson.id}" ] ], pushed(push, lisa)
          assert_equal [ booked + [ "student" ] ], notices(lisa_headers)

          get "/home/lessons/#{lesson.id}"
          assert_response :ok
          assert_includes response.body, "Booked"
          assert_includes response.body, "Wed 16 Dec, 9:00 am"
          assert_not_includes response.body, "If someone else is confirmed"

          get "/api/v1/student/lessons/#{lesson.id}", headers: lisa_headers
          assert_response :ok
          assert_equal [ "Booked", true, "Wed 16 Dec, 9:00 am" ], response.parsed_body.values_at("status", "booked", "when")
        end

        # 5. Daniel's schedule shows the lesson as confirmed, and it is no longer a request.
        travel_to(t("2026-12-12 09:20")) do
          get "/api/v1/coach/schedule", headers: daniel_headers
          row = response.parsed_body["lessons"].find { _1["id"] == lesson.id }
          assert row, "Daniel's schedule doesn't show Chloe's lesson"
          assert_equal [ "confirmed", "Chloe", "2026-12-16T09:00:00+08:00" ], row.values_at("status", "learner_name", "starts_at")

          get "/api/v1/coach/requests", headers: daniel_headers
          assert_response :ok
          assert_nil response.parsed_body["requests"].find { _1.dig("lesson", "id") == lesson.id }, "the request is still waiting after it was accepted"
        end

        assert_empty ActionMailer::Base.deliveries, "a booking request, or an answer her phone was told of, sent an email (spec: Channels)"
      end
    end
  end
end
