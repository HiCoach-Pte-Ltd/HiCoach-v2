require "test_helper"
require_relative "../admin/admin_test_helper"

# Three stories about a charged lesson Lisa and Daniel disagree about, each from a fresh lesson, across the
# sides people use (Lisa's pages on hicoach.app and the student API, Daniel's coach app, and the admin
# panel where staff decide). Each step checks what that person sees or is sent; the phones' notices go to
# Push::Fake and the refund to the fake gateway, so nothing leaves the test.
#
# 1. Lisa reports a problem, Daniel sends his side, and staff give back half the lesson: the money goes
#    back to Lisa's card and comes off Daniel's wallet, and both see the decision.
# 2. Lisa reports a problem and staff leave the lesson as it is: nothing goes back and Daniel's pay is
#    his to withdraw.
# 3. Lisa reports a no-show Daniel doesn't answer, so the lesson is cancelled; Daniel reports it, and staff
#    charge the lesson after all: Lisa's card is charged and Daniel is paid.
#
# Money is never worked out here: what is charged, refunded and earned comes from Fees and the lesson's
# own price.
class DisagreementStoryTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include AdminTestHelper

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

  # The sentences on the page just fetched, so a failed check shows what the page said and not its whole HTML.
  def sentences = css_select("main p").map { _1.text.squish }

  # The payment lines on Lisa's lesson page just fetched, tidied.
  def dd_texts = css_select("dd").map { _1.text.squish }

  def sign_in_lisa(return_to: "/home")
    post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: return_to }
    assert_redirected_to return_to
  end

  # The start of the first two stories: on Sat 12 Dec Lisa books Chloe for Wed 16 Dec, 9 to 10 am (S$80) from
  # Daniel's page with a new card, Daniel accepts, and the lesson ends and is charged by the jobs as
  # production runs them (charges every 5 minutes from :01, holds from :02). Leaves Lisa signed in on
  # hicoach.app. Returns the lesson.
  def book_and_charge(fake, daniel_headers)
    lesson = book_and_accept(daniel_headers)
    travel_to(t("2026-12-16 10:01")) { CardChargesJob.perform_now }
    travel_to(t("2026-12-16 10:02")) { CardHoldsJob.perform_now }
    assert_equal 1, fake.captured.size, "Lisa's card wasn't charged once when the lesson ended"
    lesson
  end

  # Lisa books and Daniel accepts (above), with the card's hold placed by the booking.
  def book_and_accept(daniel_headers)
    lesson = nil
    travel_to(t("2026-12-12 08:45")) do
      sign_in_lisa(return_to: PAGE)
      post "/account/card/setup", as: :json
      intent = response.parsed_body.fetch("intent_id")
      Payments.gateway.complete_setup(intent)
      post "/account/card", params: { intent_id: intent }, as: :json
      assert_response :ok

      perform_enqueued_jobs do
        post "#{PAGE}/book", params: { length: "60", times: [ WED_9AM ], learner_id: learners(:chloe).id }
      end
      lesson = Lesson.find(response.location[/\h{8}(-\h{4}){3}-\h{12}\z/])
    end
    travel_to(t("2026-12-12 09:10")) do
      perform_enqueued_jobs { post "/api/v1/coach/bookings/#{lesson.id}/accept", headers: daniel_headers }
      assert_response :ok, "Daniel couldn't accept: #{response.body}"
    end
    assert_equal 8000, lesson.price_cents, "an hour at Daniel's S$80 rate"
    lesson
  end

  # Lisa, signed in on hicoach.app, reports a problem on the lesson's page, as the Report button leads to.
  def lisa_reports(lesson, text)
    get "/home/lessons/#{lesson.id}"
    assert_select "a[href=?]", "/home/lessons/#{lesson.id}/disagree", "Report"
    get "/home/lessons/#{lesson.id}/disagree"
    assert_response :ok
    assert_includes css_select("h1").map { _1.text.squish }, "Report a problem with this lesson"
    perform_enqueued_jobs { post "/home/lessons/#{lesson.id}/disagree", params: { text: text } }
    assert_redirected_to "/home/lessons/#{lesson.id}"
    follow_redirect!
    assert_includes css_select("[role=status], .notice").map { _1.text.squish }, "Sent. Daniel is told, and HiCoach looks into it."
  end

  # Staff open the Disagreements page, which lists this lesson (the block gets the page's words), and decide.
  def staff_decide(lesson, choice, why)
    sign_in_approver
    get admin_disagreements_path
    assert_response :ok
    page = CGI.unescapeHTML(response.body)
    assert_includes page, "Chloe with Daniel Reyes, Wed 16 Dec 2026, 9:00 am"
    yield page if block_given?
    disagreement = lesson.reload.disagreement
    perform_enqueued_jobs { post decide_admin_disagreement_path(disagreement), params: { choice: choice, decision: why } }
    follow_redirect!
    page = CGI.unescapeHTML(response.body)
    reset!
    sign_in_lisa
    page
  end

  test "Lisa reports a problem, Daniel sends his side, staff give back half the lesson, and both see the money move" do
    with_payments do |fake|
      with_push do |push|
        give_phone(daniel.user)
        give_phone(lisa)
        daniel_headers = auth(:daniel)
        lisa_headers = auth(:lisa)
        lesson = book_and_charge(fake, daniel_headers)
        charge_cents = lesson.fee.charge_cents(lesson.price_cents)
        receives_cents = lesson.fee.coach_receives_cents(lesson.price_cents)
        half_cents = Lesson.price_cents_for(lesson.rate_cents, 30)
        hold = fake.captured.sole.first
        push.sent.clear
        ActionMailer::Base.deliveries.clear

        # 1. Wed 16 Dec, 10:30, 30 minutes after the lesson ended: Lisa reports that Daniel left at 9:30.
        travel_to(t("2026-12-16 10:30")) do
          lisa_reports(lesson, "Daniel left at 9:30.")
        end

        # 2. Daniel is told, in his phone and his list; Lisa is not. His pay for the lesson waits.
        travel_to(t("2026-12-16 10:35")) do
          told = [ "Disagreement", "Lisa disagrees about Chloe's lesson on Wed 16 Dec, 9:00 am. Send your side, then HiCoach decides." ]
          assert_equal [ told + [ "/schedule?show=requests" ] ], pushed(push, daniel.user)
          assert_equal [], pushed(push, lisa)
          assert_includes notices(daniel_headers), told + [ "coach" ]

          get "/api/v1/coach/lessons/#{lesson.id}", headers: daniel_headers
          assert_response :ok
          assert_equal [ "Disagreement", "Lisa disagrees about this lesson. Send your side, then HiCoach decides. Your pay for it waits until then." ],
                       response.parsed_body["disagreement"].values_at("title", "line")
          assert_equal [ [ "Lisa wrote", "Daniel left at 9:30." ] ],
                       response.parsed_body.dig("disagreement", "messages").map { _1.values_at("label", "text") }

          # Daniel's money for the lesson now waits for HiCoach, not for a day.
          body = wallet(daniel_headers)
          assert_equal "#{Copy.money(receives_cents)} waits until HiCoach decides about a lesson.", body["disagreed_line"]
          row = body["earnings"].find { _1["dated_on"] == "2026-12-16" && _1["title"] == "Lesson with Chloe" }
          assert row, "Daniel's wallet has no line for Chloe's lesson: #{body['earnings'].first(3).inspect}"
          assert_equal [ receives_cents, nil ], row.values_at("amount_cents", "available_on"), "the lesson's money shows a day it becomes available"
          assert_nil body["pending"].find { _1["available_on"] == "2026-12-18" }, "the lesson's money still shows a day it becomes available"
        end

        # 3. Daniel sends his side from the coach app. Lisa is told.
        travel_to(t("2026-12-16 11:00")) do
          perform_enqueued_jobs do
            post "/api/v1/coach/lessons/#{lesson.id}/disagreement", headers: daniel_headers, as: :json,
                                                                    params: { text: "I stayed until 10, Chloe's mum was there." }
          end
          assert_response :ok, "Daniel couldn't send his side: #{response.body}"
          assert_equal "HiCoach has both sides and decides next. Your pay for it waits until then.", response.parsed_body.dig("disagreement", "line")
          assert_equal [ [ "Lisa wrote", "Daniel left at 9:30." ], [ "You wrote", "I stayed until 10, Chloe's mum was there." ] ],
                       response.parsed_body.dig("disagreement", "messages").map { _1.values_at("label", "text") }

          told = [ "Disagreement", "Daniel sent their side about Chloe's lesson on Wed 16 Dec, 9:00 am. HiCoach has both sides and decides next." ]
          assert_includes pushed(push, lisa), told + [ "/my/lessons/#{lesson.id}/disagreement" ]
        end

        credit_before = CreditBatch.where(payer: lisa, coach_profile: daniel).count

        # 4. Thu 17 Dec, 1 pm: staff open the page, see both sides and give back 30 minutes.
        decided = travel_to(t("2026-12-17 13:00")) do
          staff_decide(lesson, "refunded-30", "The court booking shows Daniel's hour ended at 9:30.") do |page|
            [ "Daniel left at 9:30.", "I stayed until 10, Chloe's mum was there.",
              "Give back 30 min: #{Copy.money(half_cents)} to Lisa's card", "Give back 1 h (all of it): #{Copy.money(charge_cents)} to Lisa's card" ]
              .each { assert_includes page, _1 }
          end
        end
        assert_includes decided, "Decided: it goes back to the student. Both sides are told."
        assert_includes decided, "Gave back 30 min: #{Copy.money(half_cents)} to the card"

        # 5. The refund goes to Airwallex when staff decide (within minutes, the spec says), and the check that
        # runs at :06 and :16 doesn't send it again. It goes to Lisa's card only.
        travel_to(t("2026-12-17 13:06")) { CardRefundsJob.perform_now }
        travel_to(t("2026-12-17 13:16")) { CardRefundsJob.perform_now }
        sent = fake.refunds.values
        assert_equal 1, sent.size, "the refund wasn't sent to Airwallex once"
        assert_equal [ half_cents, hold ], [ sent.first[:amount_cents], sent.first[:intent_id] ]
        assert_equal [ [ hold, charge_cents ] ], fake.captured, "something other than the refund moved on Lisa's card"

        # 6. Lisa sees the decision, with the refund, on her page, in the app's API and in her list.
        travel_to(t("2026-12-17 13:20")) do
          get "/home/lessons/#{lesson.id}"
          assert_response :ok
          line = "HiCoach looked into it. #{Copy.money(half_cents)} goes back to your card. The bank can take some days to show it."
          assert_includes sentences, line
          assert_includes css_select("main").text.squish, "The court booking shows Daniel's hour ended at 9:30."
          assert_includes dd_texts, "#{Copy.money(charge_cents)} charged to your card, #{Copy.money(half_cents)} is going back"

          get "/api/v1/student/lessons/#{lesson.id}", headers: lisa_headers
          assert_equal line, response.parsed_body.dig("disagreement", "line")
          assert_equal "HiCoach wrote", response.parsed_body.dig("disagreement", "messages").last["label"]
          assert_nil response.parsed_body["report_disagreement"], "Lisa can still report a lesson HiCoach decided"
          assert_equal credit_before, CreditBatch.where(payer: lisa, coach_profile: daniel).count, "Lisa got credit for a refund paid to her card"

          told = [ "Disagreement decided", "Chloe's lesson on Wed 16 Dec, 9:00 am: #{line}" ]
          assert_includes pushed(push, lisa), told + [ "/my/lessons/#{lesson.id}/disagreement" ]
          assert_includes notices(lisa_headers), told + [ "student" ]
        end

        # The card's side accepts it, the next check records that, and Lisa's page says it went back.
        fake.refund_becomes(fake.refunds.keys.sole, "ACCEPTED")
        travel_to(t("2026-12-17 13:26")) do
          CardRefundsJob.perform_now
          get "/home/lessons/#{lesson.id}"
          assert_includes dd_texts, "#{Copy.money(charge_cents)} charged to your card, #{Copy.money(half_cents)} went back"
        end

        # 7. Daniel sees the decision, and what comes off his wallet: the refund, the fee included, from the
        # same day his pay for the lesson comes in (Fri 18 Dec).
        travel_to(t("2026-12-17 13:30")) do
          line = "HiCoach looked into it. #{Copy.money(half_cents)} goes back to Lisa's card and comes off your wallet."
          get "/api/v1/coach/lessons/#{lesson.id}", headers: daniel_headers
          assert_equal "HiCoach looked into it. #{Copy.money(half_cents)} went back to Lisa's card and came off your wallet.",
                       response.parsed_body.dig("disagreement", "line"), "the card has it by now"
          told = [ "Disagreement decided", "The lesson with Chloe on Wed 16 Dec, 9:00 am: #{line}" ]
          assert_includes pushed(push, daniel.user), told + [ "/lessons/#{lesson.id}" ]
          assert_includes notices(daniel_headers), told + [ "coach" ]

          body = wallet(daniel_headers)
          assert_nil body["disagreed_line"], "Daniel's money still waits after HiCoach decided"
          rows = body["earnings"].select { _1["dated_on"].in?(%w[2026-12-16 2026-12-17]) && _1["title"].to_s.include?("Chloe") }
          assert_equal [ receives_cents, -half_cents ].sort, rows.pluck("amount_cents").sort,
                       "Daniel's wallet doesn't show his pay and the refund: #{rows.inspect}"
          assert_equal [ [ receives_cents - half_cents, "2026-12-18" ] ],
                       body["pending"].map { _1.values_at("amount_cents", "available_on") }.select { _1.last == "2026-12-18" },
                       "his pay and the refund should wait for the same day"
        end

        # 8. Once 48 hours have passed what is left is Daniel's to withdraw: his pay less what went back.
        before = travel_to(t("2026-12-18 09:59")) { wallet(daniel_headers) }
        after = travel_to(t("2026-12-18 10:01")) { wallet(daniel_headers) }
        assert_equal receives_cents - half_cents, after["available_cents"] - before["available_cents"]
        assert_empty ActionMailer::Base.deliveries, "a disagreement sent an email (spec: nobody is emailed)"
      end
    end
  end

  test "Lisa reports a problem and staff leave the lesson as it is: nothing goes back and Daniel's pay is released" do
    with_payments do |fake|
      with_push do |push|
        give_phone(daniel.user)
        give_phone(lisa)
        daniel_headers = auth(:daniel)
        lisa_headers = auth(:lisa)
        lesson = book_and_charge(fake, daniel_headers)
        charge_cents = lesson.fee.charge_cents(lesson.price_cents)
        receives_cents = lesson.fee.coach_receives_cents(lesson.price_cents)
        push.sent.clear
        ActionMailer::Base.deliveries.clear

        travel_to(t("2026-12-16 10:30")) { lisa_reports(lesson, "Daniel left at 9:30.") }
        travel_to(t("2026-12-16 10:35")) do
          assert_equal "#{Copy.money(receives_cents)} waits until HiCoach decides about a lesson.", wallet(daniel_headers)["disagreed_line"]
        end

        # Staff decide for Daniel on Thu 17 Dec, 1 pm, before he has sent his side (they may).
        decided = travel_to(t("2026-12-17 13:00")) do
          staff_decide(lesson, "unchanged", "The court booking shows the lesson ran to 10.")
        end
        assert_includes decided, "Decided: the lesson stays as it is. Both sides are told."

        # No refund is sent, and Lisa's card is not touched again.
        assert_empty fake.refunds, "money was sent back to Lisa's card although staff left the lesson as it is"
        travel_to(t("2026-12-17 13:06")) { CardRefundsJob.perform_now }
        assert_empty fake.refunds, "money was sent back to Lisa's card although staff left the lesson as it is"
        assert_equal 1, fake.captured.size, "Lisa's card was charged again"

        # Both sides see the decision and what it means for them.
        travel_to(t("2026-12-17 13:20")) do
          line = "HiCoach looked into it and the lesson stays as it is."
          get "/home/lessons/#{lesson.id}"
          assert_includes sentences, line
          assert_includes css_select("main").text.squish, "The court booking shows the lesson ran to 10."
          assert_includes dd_texts, "#{Copy.money(charge_cents)} charged to your card"
          get "/api/v1/student/lessons/#{lesson.id}", headers: lisa_headers
          assert_equal line, response.parsed_body.dig("disagreement", "line")

          get "/api/v1/coach/lessons/#{lesson.id}", headers: daniel_headers
          assert_equal line, response.parsed_body.dig("disagreement", "line")
          assert_equal "HiCoach wrote", response.parsed_body.dig("disagreement", "messages").last["label"]

          told = [ "Disagreement decided", "Chloe's lesson on Wed 16 Dec, 9:00 am: #{line}" ]
          daniel_told = [ "Disagreement decided", "The lesson with Chloe on Wed 16 Dec, 9:00 am: #{line}" ]
          assert_includes pushed(push, lisa), told + [ "/my/lessons/#{lesson.id}/disagreement" ]
          assert_includes pushed(push, daniel.user), daniel_told + [ "/lessons/#{lesson.id}" ]
          assert_includes notices(lisa_headers), told + [ "student" ]
          assert_includes notices(daniel_headers), daniel_told + [ "coach" ]
        end

        # Daniel's pay no longer waits for HiCoach: it is dated again, and is his to withdraw 48 hours after the lesson.
        travel_to(t("2026-12-17 13:25")) do
          body = wallet(daniel_headers)
          assert_nil body["disagreed_line"]
          assert_equal [ receives_cents, "2026-12-18" ],
                       body["pending"].find { _1["available_on"] == "2026-12-18" }.values_at("amount_cents", "available_on")
          assert_empty body["earnings"].select { _1["amount_cents"].negative? }, "something came off Daniel's wallet"
        end
        before = travel_to(t("2026-12-18 09:59")) { wallet(daniel_headers) }
        after = travel_to(t("2026-12-18 10:01")) { wallet(daniel_headers) }
        assert_equal receives_cents, after["available_cents"] - before["available_cents"]
        assert_empty ActionMailer::Base.deliveries, "a disagreement sent an email (spec: nobody is emailed)"
      end
    end
  end

  test "Lisa reports no-show, Daniel doesn't answer, Daniel reports it, and staff charge the lesson after all" do
    with_payments do |fake|
      with_push do |push|
        give_phone(daniel.user)
        give_phone(lisa)
        daniel_headers = auth(:daniel)
        lisa_headers = auth(:lisa)
        lesson = book_and_accept(daniel_headers)
        charge_cents = lesson.fee.charge_cents(lesson.price_cents)
        receives_cents = lesson.fee.coach_receives_cents(lesson.price_cents)
        ActionMailer::Base.deliveries.clear

        # 1. Wed 16 Dec, 9:15: Lisa says Daniel didn't show up. Daniel has until midnight and says nothing.
        travel_to(t("2026-12-16 09:15")) do
          perform_enqueued_jobs { post "/home/lessons/#{lesson.id}/no-show" }
          assert_redirected_to "/home/lessons/#{lesson.id}"
        end
        travel_to(t("2026-12-16 23:59")) { LapseRequestsJob.perform_now }
        assert_equal "confirmed", lesson.reload.status, "the report was settled before the day ended"
        travel_to(t("2026-12-17 00:00")) { perform_enqueued_jobs { LapseRequestsJob.perform_now } }
        assert_equal [ "cancelled", "coach_no_show" ], [ lesson.reload.status, lesson.cancellation.reason ]

        # 2. Lisa isn't charged, and Daniel earns nothing.
        travel_to(t("2026-12-17 00:06")) { CardChargesJob.perform_now }
        assert_empty fake.captured, "Lisa's card was charged for a lesson cancelled for a coach no-show"
        travel_to(t("2026-12-17 00:10")) do
          assert_empty wallet(daniel_headers)["earnings"].select { _1["dated_on"] >= "2026-12-16" }, "Daniel earned from a lesson cancelled for his no-show"
        end

        # 3. Thu 17 Dec, 9 am: Daniel was there, and says so in the coach app. Lisa is told.
        push.sent.clear
        travel_to(t("2026-12-17 09:00")) do
          perform_enqueued_jobs do
            post "/api/v1/coach/lessons/#{lesson.id}/disagreement", headers: daniel_headers, as: :json,
                                                                    params: { text: "I was on court from 8:50, ask the caretaker." }
          end
          assert_response :ok, "Daniel couldn't report the no-show: #{response.body}"
          told = [ "Disagreement", "Daniel disagrees about Chloe's lesson on Wed 16 Dec, 9:00 am. Send your side, then HiCoach decides." ]
          assert_equal [ told + [ "/my/lessons/#{lesson.id}/disagreement" ] ], pushed(push, lisa)
          assert_includes notices(lisa_headers), told + [ "student" ]
        end

        # 4. Staff see it and charge the lesson after all.
        push.sent.clear
        decided = travel_to(t("2026-12-17 13:00")) do
          staff_decide(lesson, "charged", "The caretaker confirms Daniel was on court at 8:50.") do |page|
            assert_includes page, "Charge it after all: #{Copy.money(charge_cents)}"
          end
        end
        assert_includes decided, "Decided: the lesson is charged within a few minutes. Both sides are told."
        assert_equal "confirmed", lesson.reload.status
        travel_to(t("2026-12-17 13:00")) do
          get "/api/v1/coach/lessons/#{lesson.id}", headers: daniel_headers
          assert_includes response.parsed_body.dig("disagreement", "line"), "so it is charged in full. You're paid once Lisa's payment goes through."
        end

        # 5. The jobs run as production schedules them; Lisa's card is charged once, nothing goes back.
        travel_to(t("2026-12-17 13:01")) { CardChargesJob.perform_now }
        travel_to(t("2026-12-17 13:06")) { CardChargesJob.perform_now }
        assert_equal [ charge_cents ], fake.captured.map(&:last), "Lisa's card wasn't charged the lesson's price once after staff decided"
        assert_empty fake.refunds

        # 6. Both sides see the decision; Daniel's pay comes in, pending 48 hours from the lesson's end.
        travel_to(t("2026-12-17 13:10")) do
          line = "HiCoach looked into it and decided the lesson went ahead, so it is charged in full."
          get "/home/lessons/#{lesson.id}"
          assert_includes sentences, line
          assert_includes dd_texts, "#{Copy.money(charge_cents)} charged to your card"
          get "/api/v1/coach/lessons/#{lesson.id}", headers: daniel_headers
          # He was told before the charge. Now that it went through, the lesson doesn't say he waits for it.
          assert_equal line, response.parsed_body.dig("disagreement", "line")
          daniel_line = "#{line} You're paid once Lisa's payment goes through."
          told = [ "Disagreement decided", "Chloe's lesson on Wed 16 Dec, 9:00 am: #{line}" ]
          daniel_told = [ "Disagreement decided", "The lesson with Chloe on Wed 16 Dec, 9:00 am: #{daniel_line}" ]
          assert_equal [ told + [ "/my/lessons/#{lesson.id}/disagreement" ] ], pushed(push, lisa)
          assert_equal [ daniel_told + [ "/lessons/#{lesson.id}" ] ], pushed(push, daniel.user)
          assert_includes notices(lisa_headers), told + [ "student" ]
          assert_includes notices(daniel_headers), daniel_told + [ "coach" ]
          row = wallet(daniel_headers)["earnings"].find { _1["title"] == "Lesson with Chloe" && _1["dated_on"] >= "2026-12-16" }
          assert row, "Daniel's wallet has no line for Chloe's lesson after staff charged it"
          assert_equal [ receives_cents, "2026-12-18" ], row.values_at("amount_cents", "available_on")
        end
        assert_empty ActionMailer::Base.deliveries, "a disagreement sent an email (spec: nobody is emailed)"
      end
    end
  end
end
