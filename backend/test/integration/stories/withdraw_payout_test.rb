require "test_helper"
require_relative "../admin/admin_test_helper"

# Daniel's lesson money, from the wallet to his bank, across the sides people use: the coach app (Daniel's
# wallet and his withdrawal), the admin panel's Payouts page where staff approve the Sunday list, and
# Airwallex (the fake gateway) which sends the transfer and says when it is paid. Each step checks what
# that person sees or is sent.
#
# 1. A lesson Lisa paid for becomes Daniel's to withdraw 48 hours after it ends. He withdraws on Fri 18 Dec,
#    staff approve the list on Sun 20 Dec, Airwallex sends it and pays it, and Daniel is told.
# 2. What can't be withdrawn is refused and nothing moves: money still in its 48 hours, no bank account,
#    and money already asked for.
# 3. The bank turns the transfer away: the money does not go back into the wallet, Daniel is told, he
#    replaces his bank account and staff send it again.
#
# Money is never worked out here: what Daniel earns comes from Fees and the lesson's own price, and a
# withdrawal takes exactly that (the spec has no minimum and no fee).
class WithdrawPayoutStoryTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include AdminTestHelper

  PAGE = "/daniel-reyes".freeze
  WED_9AM = "2026-12-16T09:00:00+08:00".freeze
  # Airwallex's reason for a transfer it couldn't make, as the admin Payouts tests use.
  BANK_SAYS = "90101: Invalid account name/number".freeze

  def daniel = coach_profiles(:daniel)
  def lisa = users(:lisa)

  # Daniel teaches tennis at S$80 an hour, and Chloe (Lisa's daughter) is already his student. What was in his
  # wallet before this story (the fixtures' earlier lessons, all past their 48 hours by Tue 15 Dec) was withdrawn
  # that day and paid on Wed 16 Dec, so the money in his wallet from Fri 18 Dec is the lesson of this story and
  # nothing else. (A history row only: no Payout, and nothing here reads it.)
  setup do
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    CoachStudent.create!(coach_profile: daniel, payer: lisa, learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    Coach::Withdraw.new(daniel, now: t("2026-12-15 12:00")).call.update!(status: "paid", paid_on: Date.new(2026, 12, 16))
  end

  def wallet(headers)
    get "/api/v1/coach/wallet", headers: headers
    assert_response :ok
    response.parsed_body
  end

  # What Daniel's wallet says about the withdrawal with this id.
  def withdrawal_line(body, id) = body["withdrawals"].find { _1["id"] == id }&.fetch("line")

  def notices(headers)
    get "/api/v1/notifications", headers: headers
    assert_response :ok
    response.parsed_body["notifications"].map { _1.values_at("title", "body", "side") }
  end

  # What the phones of one person were sent: [title, words, app address].
  def pushed(fake, user)
    fake.sent.select { _1.first.user == user }.map { _1.last.then { |m| [ m.title, m.body, m.address ] } }
  end

  def withdraw(headers, **params)
    post "/api/v1/coach/withdrawals", headers: headers, params: params, as: :json
  end

  # Staff, signed in fresh, open the Payouts page. Returns nothing: the page is the response.
  def staff_open_payouts
    reset!
    sign_in_approver
    get admin_payouts_path
    assert_response :ok
  end

  # The rows of one of the page's sections, as the words a person reads.
  def rows(section) = css_select("##{section} tbody tr").map { _1.text.squish }

  # The rows about Daniel in a section: "approve" (To send now), "sending" (With Airwallex), "coming" (For a later
  # Sunday) or "lately" (the table of payouts that were paid or failed).
  def daniels(section)
    all = if section == "lately" # the table under the "Lately" heading, which has no id of its own
      document_root_element.xpath("//h2[normalize-space()='Lately']/following-sibling::*[1]//tbody/tr").map { _1.text.squish }
    else
      rows(section)
    end
    all.grep(/Daniel Reyes/)
  end

  # The one row about Daniel in a section, failing with what the section shows when there is not exactly one.
  def daniel_row(section)
    found = daniels(section)
    assert_equal 1, found.size, "the #{section} part of the Payouts page shows #{found.size} rows for Daniel: #{found.inspect}"
    found.first
  end

  # The notices at the top of the admin page just fetched, so a failed check shows what the page said.
  def flashes = css_select(".admin-flash").map { _1.text.squish }

  # What the Approve button's form sends: the page's own count and total.
  def approve_form
    [ css_select("input[name=count]").first["value"], css_select("input[name=total_cents]").first["value"] ]
  end

  def lisa_signs_in(return_to)
    post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: return_to }
    assert_redirected_to return_to
  end

  # On Sat 12 Dec Lisa books Chloe for Wed 16 Dec, 9 to 10 am (S$80) from Daniel's page with a new card,
  # Daniel accepts, and the lesson ends and is charged by the jobs as production runs them (charges every
  # 5 minutes from :01, holds from :02). Returns the lesson.
  def book_and_charge(fake, daniel_headers)
    lesson = nil
    travel_to(t("2026-12-12 08:45")) do
      lisa_signs_in(PAGE)
      post "/account/card/setup", as: :json
      intent = response.parsed_body.fetch("intent_id")
      fake.complete_setup(intent)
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
    travel_to(t("2026-12-16 10:01")) { CardChargesJob.perform_now }
    travel_to(t("2026-12-16 10:02")) { CardHoldsJob.perform_now }
    assert_equal 1, fake.captured.size, "Lisa's card wasn't charged once when the lesson ended"
    reset!
    lesson
  end

  test "Daniel withdraws what the lesson earned, staff approve it on Sunday, Airwallex pays it and Daniel is told" do
    with_payments do |fake|
      with_push do |push|
        give_phone(daniel.user)
        give_phone(lisa)
        daniel_headers = auth(:daniel)
        lesson = book_and_charge(fake, daniel_headers)
        receives_cents = lesson.fee.coach_receives_cents(lesson.price_cents)
        money = Copy.money(receives_cents)
        push.sent.clear
        ActionMailer::Base.deliveries.clear

        # 1. Fri 18 Dec, 9:59 am: the lesson ended on Wed at 10 am, so its money is still pending.
        travel_to(t("2026-12-18 09:59")) do
          body = wallet(daniel_headers)
          assert_equal [ 0, receives_cents ], body.values_at("available_cents", "pending_cents"),
                       "the lesson's money isn't pending [available, pending] 48 hours after it ended less a minute"
          assert_equal 0, body.dig("withdraw", "amount_cents"), "Daniel is offered money still in its 48 hours"
        end

        # 2. At 10:01 it is his. The wallet says what a withdrawal would take, and when it reaches his bank.
        id = nil
        travel_to(t("2026-12-18 10:01")) do
          body = wallet(daniel_headers)
          assert_equal [ receives_cents, 0 ], body.values_at("available_cents", "pending_cents")
          assert_equal [ receives_cents, "2026-12-20", "Withdraw by Sat 19 Dec, 11:59 pm to be paid on Sun 20 Dec." ],
                       body["withdraw"].values_at("amount_cents", "paid_on", "line")
          assert_equal "Withdrawals go to your DBS / POSB account ending 4321.", body.dig("bank_account", "line")
          assert_nil body["on_the_way"]
        end

        # 3. Daniel withdraws, with no fee and no amount to type: the whole of it, to be paid on Sunday.
        travel_to(t("2026-12-18 10:30")) do
          withdraw(daniel_headers)
          assert_response :created, "Daniel couldn't withdraw: #{response.body}"
          body = response.parsed_body
          id = body["withdrawals"].first["id"]
          assert_equal [ receives_cents, "requested", "To be paid on Sun 20 Dec" ],
                       body["withdrawals"].first.values_at("amount_cents", "status", "line")
          assert_equal [ 0, 0 ], body.values_at("available_cents", "pending_cents")
          assert_equal [ receives_cents, "2026-12-20", "#{money} is to be paid on Sun 20 Dec." ],
                       body["on_the_way"].values_at("amount_cents", "paid_on", "line")
          assert_equal 0, body.dig("withdraw", "amount_cents"), "the wallet still offers money Daniel has withdrawn"

          # The wallet he opens next says the same.
          assert_equal body["withdrawals"].first, wallet(daniel_headers)["withdrawals"].first
        end
        assert_equal [ receives_cents, "requested" ], Withdrawal.find(id).values_at(:amount_cents, :status)

        # 4. Staff see it at once, waiting for its Sunday: not on the list to send yet.
        travel_to(t("2026-12-18 11:00")) do
          staff_open_payouts
          assert_match(/\ADaniel Reyes #{Regexp.escape(money)} DBS \/ POSB account ending 4321 Sun 20 Dec/, daniel_row("coming"))
          assert_empty daniels("approve"), "Daniel's payout is on the list to send before its Sunday"
        end

        # 5. Sun 20 Dec, 10 am: the list shows Daniel's money ready; staff approve it and Airwallex gets the transfer.
        travel_to(t("2026-12-20 10:00")) do
          staff_open_payouts
          assert_match(/Daniel Reyes #{Regexp.escape(money)} DBS \/ POSB account ending 4321 .* Ready/, daniel_row("approve"))
          count, total = approve_form
          assert_equal [ "1", receives_cents.to_s ], [ count, total ], "the list isn't just Daniel's payout: [count, total]"
          assert_equal [ "Approve and send #{money} in 1 payout" ], css_select("button").map { _1.text.squish }.grep(/\AApprove and send/)

          perform_enqueued_jobs { post approve_admin_payouts_path, params: { count: count, total_cents: total } }
          assert_redirected_to admin_payouts_path
          follow_redirect!
          assert_includes flashes, "Approved. 1 payout is being sent: #{money} in all. This page shows what Airwallex says came of each."
        end
        payout = Withdrawal.find(id).payouts.sole
        assert_equal [ receives_cents, "dbs", "4321", "sent" ], payout.values_at(:amount_cents, :bank, :last4, :status)
        transfer = fake.payouts.fetch(payout.airwallex_id)
        assert_equal [ receives_cents, "ben_fixture_daniel", "HiCoach payout" ], transfer.values_at(:amount_cents, :recipient_id, :reference)

        # 6. Both sides now say it is on its way: Daniel's wallet, and staff's page under "With Airwallex".
        travel_to(t("2026-12-20 10:02")) do
          body = wallet(daniel_headers)
          assert_equal [ "sending", "On its way to your bank" ], body["withdrawals"].find { _1["id"] == id }.values_at("status", "line")
          assert_equal "#{money} is on its way to your bank.", body.dig("on_the_way", "line")
          assert_equal 0, body["available_cents"]

          staff_open_payouts
          assert_match(/Daniel Reyes #{Regexp.escape(money)} DBS \/ POSB account ending 4321 .* Being sent/, daniel_row("sending"))
          assert_empty daniels("approve"), "Daniel's payout is still on the list to send"
        end
        assert_empty pushed(push, daniel.user), "Daniel was told it was paid before it was"

        # 7. The check at :04 finds Airwallex still sending it, and starts and sends nothing a second time.
        travel_to(t("2026-12-20 10:04")) { PayoutsJob.perform_now }
        assert_equal [ 1, 1 ], [ Withdrawal.find(id).payouts.count, fake.payouts.size ], "the payout was started or sent twice [payouts, transfers]"
        assert_equal "sent", payout.reload.status

        # 8. Airwallex pays it. The next check (every 5 minutes from :04) records it, and Daniel is told.
        fake.payout_becomes(payout.airwallex_id, "PAID")
        travel_to(t("2026-12-20 10:09")) { perform_enqueued_jobs { PayoutsJob.perform_now } }
        told = [ "Withdrawal paid", "#{money} was paid to your bank account.", "/wallet" ]
        assert_equal [ told ], pushed(push, daniel.user)
        # It is watched for 3 days after it is paid, so the next check asks again and must not tell him again.
        travel_to(t("2026-12-20 10:14")) { perform_enqueued_jobs { PayoutsJob.perform_now } }
        assert_equal [ told ], pushed(push, daniel.user), "Daniel was told twice that it was paid"
        assert_empty pushed(push, lisa), "Lisa was sent something about Daniel's payout"

        travel_to(t("2026-12-20 10:15")) do
          assert_includes notices(daniel_headers), [ told.first, told.second.sub("bank account", "DBS / POSB account ending 4321"), "coach" ]
          body = wallet(daniel_headers)
          assert_equal [ "paid", "Paid on Sun 20 Dec" ], body["withdrawals"].find { _1["id"] == id }.values_at("status", "line")
          assert_nil body["on_the_way"], "Daniel's wallet still says the money is on its way"
          assert_equal 0, body["available_cents"]

          staff_open_payouts
          assert_empty daniels("sending"), "the payout is still under With Airwallex"
          assert_match(/Daniel Reyes #{Regexp.escape(money)} DBS \/ POSB account ending 4321 .* Paid Sun 20 Dec 2026, 10:09 am/,
                       daniel_row("lately"))
        end
        assert_empty ActionMailer::Base.deliveries, "a payout sent an email (spec: the coach gets a notification)"
      end
    end
  end

  test "what can't be withdrawn is refused with a readable error, and nothing moves" do
    with_payments do |fake|
      daniel_headers = auth(:daniel)
      lesson = book_and_charge(fake, daniel_headers)
      receives_cents = lesson.fee.coach_receives_cents(lesson.price_cents)
      refused = "There is nothing to withdraw yet."

      # Everything a refused withdrawal must leave alone: Daniel's withdrawals, his wallet, and the list staff see.
      untouched = lambda do |before|
        assert_equal before, wallet(daniel_headers), "a refused withdrawal changed Daniel's wallet"
        assert_empty Withdrawal.where(coach_profile: daniel, status: "requested"), "a refused withdrawal was recorded"
        assert_empty fake.payouts
      end

      # 1. The lesson ended on Wed at 10 am: its money is Daniel's to see but not to withdraw until Fri at 10 am.
      [ "2026-12-16 10:30", "2026-12-18 09:59" ].each do |at|
        travel_to(t(at)) do
          before = wallet(daniel_headers)
          assert_equal [ 0, receives_cents ], before.values_at("available_cents", "pending_cents"),
                       "at #{at} the lesson's money isn't still pending [available, pending]"
          withdraw(daniel_headers)
          assert_response :conflict
          assert_equal [ "nothing_to_withdraw", refused ], response.parsed_body["error"].values_at("code", "message"), "at #{at}"
          untouched.call(before)

          # Staff see nothing of Daniel's: no payout on the list, none waiting for a later Sunday.
          staff_open_payouts
          assert_not_includes css_select("main").text, "Daniel Reyes"
        end
      end

      # 2. Fri 18 Dec, 10:01: the money is his, but he has no bank account, so he is asked to add one first.
      # (A state the app can't reach: a coach can replace a bank account but not remove one. It is what a coach
      # who withdrew before bank accounts were asked for has, so the test makes it directly.)
      daniel.bank_accounts.destroy_all
      travel_to(t("2026-12-18 10:01")) do
        before = wallet(daniel_headers)
        assert_equal receives_cents, before["available_cents"]
        assert_equal({ "needed" => true, "line" => "Add your bank account to withdraw." }, before["bank_account"])
        withdraw(daniel_headers)
        assert_response :conflict
        assert_equal [ "bank_account_needed", "Add your bank account before you withdraw." ], response.parsed_body["error"].values_at("code", "message")
        untouched.call(before)

        # He adds an OCBC account (the number goes to Airwallex only) and the wallet says where payouts go.
        put "/api/v1/coach/bank_account", headers: daniel_headers, as: :json,
                                          params: { bank: "ocbc", account_number: "123456789012", account_name: "Daniel Reyes" }
        assert_response :ok, "Daniel couldn't add his bank account: #{response.body}"
        assert_equal "Withdrawals go to your OCBC account ending 9012.", wallet(daniel_headers).dig("bank_account", "line")
      end

      # 3. Now he can: asking for more than he has takes what he has, and a second ask finds nothing left.
      id = nil
      travel_to(t("2026-12-18 10:05")) do
        withdraw(daniel_headers, amount_cents: receives_cents + 100_000)
        assert_response :created, "Daniel couldn't withdraw: #{response.body}"
        id = response.parsed_body["withdrawals"].first["id"]
        assert_equal receives_cents, response.parsed_body["withdrawals"].first["amount_cents"], "a withdrawal took more than the wallet held"
      end
      travel_to(t("2026-12-18 10:06")) do
        before = wallet(daniel_headers)
        assert_equal [ 0, 1 ], [ before["available_cents"], before["withdrawals"].count { _1["id"] == id } ]
        withdraw(daniel_headers)
        assert_response :conflict
        assert_equal [ "nothing_to_withdraw", "#{Copy.money(receives_cents)} is to be paid on Sun 20 Dec." ],
                     response.parsed_body["error"].values_at("code", "message")
        assert_equal before, wallet(daniel_headers), "a second withdrawal changed Daniel's wallet"
        assert_equal 1, Withdrawal.where(coach_profile: daniel, status: "requested").count, "Daniel's money was asked for twice"
      end

      # 4. On Sunday staff see the one payout, to his OCBC account.
      travel_to(t("2026-12-20 10:00")) do
        staff_open_payouts
        assert_match(/Daniel Reyes #{Regexp.escape(Copy.money(receives_cents))} OCBC account ending 9012 .* Ready/,
                     daniel_row("approve"))
      end
    end
  end

  test "the bank turns the transfer away: the money stays out of the wallet, Daniel replaces his account and staff send it again" do
    with_payments do |fake|
      with_push do |push|
        give_phone(daniel.user)
        daniel_headers = auth(:daniel)
        lesson = book_and_charge(fake, daniel_headers)
        receives_cents = lesson.fee.coach_receives_cents(lesson.price_cents)
        money = Copy.money(receives_cents)
        id = travel_to(t("2026-12-18 10:30")) do
          withdraw(daniel_headers)
          assert_response :created
          response.parsed_body["withdrawals"].first["id"]
        end

        # 1. Sun 20 Dec: staff approve it and Airwallex gets the transfer.
        travel_to(t("2026-12-20 10:00")) do
          staff_open_payouts
          count, total = approve_form
          perform_enqueued_jobs { post approve_admin_payouts_path, params: { count: count, total_cents: total } }
        end
        first = Withdrawal.find(id).payouts.sole
        assert_equal "sent", first.status
        push.sent.clear
        ActionMailer::Base.deliveries.clear

        # 2. Airwallex says the bank refused it. The next check records it and Daniel is told how to put it right.
        fake.payout_becomes(first.airwallex_id, "FAILED", failure_reason: BANK_SAYS)
        travel_to(t("2026-12-20 10:04")) { perform_enqueued_jobs { PayoutsJob.perform_now } }
        told = [ "Withdrawal not paid", "#{money} to your bank account couldn't be paid: " \
                                        "check your bank account, and HiCoach will send it again.", "/wallet" ]
        assert_equal [ told ], pushed(push, daniel.user)

        # 3. His wallet says it failed and the money has not come back: he can't withdraw it a second time.
        travel_to(t("2026-12-20 10:10")) do
          assert_includes notices(daniel_headers), [ told.first, told.second.sub("bank account", "DBS / POSB account ending 4321"), "coach" ]
          body = wallet(daniel_headers)
          assert_equal [ "failed", "Couldn't be paid: check your bank account, and HiCoach will send it again" ],
                       body["withdrawals"].find { _1["id"] == id }.values_at("status", "line")
          assert_equal "#{money} couldn't be paid: check your bank account.", body.dig("on_the_way", "line")
          assert_equal 0, body["available_cents"], "the money of a payout the bank refused went back into the wallet"
          withdraw(daniel_headers)
          assert_response :conflict
          assert_equal "nothing_to_withdraw", response.parsed_body.dig("error", "code")
        end

        # 4. Staff see it failed, with the reason and the account it went to, and can send it again.
        travel_to(t("2026-12-20 10:15")) do
          staff_open_payouts
          row = daniel_row("approve")
          assert_match(/Daniel Reyes #{Regexp.escape(money)} DBS \/ POSB account ending 4321 .* Failed .*#{Regexp.escape(BANK_SAYS)}/, row)
          assert_includes row, "Send again now"
        end

        # 5. Mon 21 Dec: Daniel replaces his bank account. The first payout to it waits until Sun 27 Dec.
        travel_to(t("2026-12-21 09:00")) do
          perform_enqueued_jobs do
            put "/api/v1/coach/bank_account", headers: daniel_headers, as: :json,
                                              params: { bank: "uob", account_number: "1234567890", account_name: "Daniel Reyes" }
          end
          assert_response :ok, "Daniel couldn't replace his bank account: #{response.body}"
          body = wallet(daniel_headers)
          assert_equal "Couldn't be paid. HiCoach will send it again, to your new bank account, on Sun 27 Dec",
                       body["withdrawals"].find { _1["id"] == id }["line"]
          assert_equal "#{money} is to be paid on Sun 27 Dec.", body.dig("on_the_way", "line")

          staff_open_payouts
          assert_includes daniel_row("approve"), "Waits: new bank account, since Mon 21 Dec. It can be sent from Sun 27 Dec"
          assert_not_includes daniel_row("approve"), "Send again now"
        end
        changed = [ "Your bank account was changed", "The first withdrawal to your bank account can be paid on Sun 27 Dec. " \
                                                     "Wasn't you? Write to hello@hicoach.app.", "/wallet" ]

        # Sun 27 Dec: staff send the money again, to the new one.
        travel_to(t("2026-12-27 09:00")) do
          staff_open_payouts
          assert_includes daniel_row("approve"), "UOB account ending 7890"
          perform_enqueued_jobs { post send_again_admin_payout_path(id), params: css_select("form[action='#{send_again_admin_payout_path(id)}'] input[type=hidden]").to_h { [ _1["name"], _1["value"] ] } }
          assert_redirected_to admin_payouts_path
          follow_redirect!
          assert_includes flashes, "Daniel Reyes's #{money} is being sent again."
        end
        second = Withdrawal.find(id).payouts.order(:created_at).last
        assert_not_equal first.id, second.id
        assert_equal [ receives_cents, "uob", "7890", "sent" ], second.values_at(:amount_cents, :bank, :last4, :status)
        assert_equal fake.payouts.fetch(second.airwallex_id)[:recipient_id], daniel.bank_accounts.current.sole.recipient_id
        travel_to(t("2026-12-27 09:02")) do
          assert_equal [ "sending", "On its way to your bank" ],
                       wallet(daniel_headers)["withdrawals"].find { _1["id"] == id }.values_at("status", "line")
        end

        # 6. It is paid; Daniel is told, naming the new account, and both sides say paid on that Sunday.
        fake.payout_becomes(second.airwallex_id, "PAID")
        travel_to(t("2026-12-27 09:04")) { perform_enqueued_jobs { PayoutsJob.perform_now } }
        paid = [ "Withdrawal paid", "#{money} was paid to your bank account.", "/wallet" ]
        assert_equal [ told, changed, paid ], pushed(push, daniel.user), "Daniel should have been told once it failed and once it was paid"
        travel_to(t("2026-12-27 09:09")) { perform_enqueued_jobs { PayoutsJob.perform_now } }
        assert_equal [ told, changed, paid ], pushed(push, daniel.user), "a later check told Daniel again"
        travel_to(t("2026-12-27 09:10")) do
          assert_includes notices(daniel_headers), [ paid.first, paid.second.sub("bank account", "UOB account ending 7890"), "coach" ]
          body = wallet(daniel_headers)
          assert_equal [ "paid", "Paid on Sun 27 Dec" ], body["withdrawals"].find { _1["id"] == id }.values_at("status", "line")
          assert_nil body["on_the_way"]
          assert_equal 0, body["available_cents"]

          staff_open_payouts
          lately = daniels("lately")
          assert_equal 2, lately.size, "staff's page should show both tries, the failed one and the paid one: #{lately.inspect}"
          assert(lately.any? { _1.include?("Failed") && _1.include?(BANK_SAYS) && _1.include?("DBS / POSB account ending 4321") })
          assert(lately.any? { _1.include?("Paid Sun 27 Dec 2026, 9:04 am") && _1.include?("UOB account ending 7890") })
        end
        assert_equal [ "Your HiCoach bank account was changed" ], ActionMailer::Base.deliveries.map(&:subject),
                     "only the changed bank account is emailed (spec: the coach gets a notification about a payout)"
      end
    end
  end

  # A withdrawal asked for by Saturday 11:59 pm is paid that Sunday; one a minute later waits for the next.
  [ [ "2026-12-19 23:59", "Sat 19 Dec", "2026-12-20", "Sun 20 Dec" ],
    [ "2026-12-20 00:00", "Sat 26 Dec", "2026-12-27", "Sun 27 Dec" ] ].each do |at, by, paid_on, sunday|
    test "a withdrawal asked for at #{at} is paid on #{sunday}" do
      with_payments do |fake|
        daniel_headers = auth(:daniel)
        lesson = book_and_charge(fake, daniel_headers)
        receives_cents = lesson.fee.coach_receives_cents(lesson.price_cents)
        money = Copy.money(receives_cents)

        travel_to(t(at)) do
          assert_equal "Withdraw by #{by}, 11:59 pm to be paid on #{sunday}.", wallet(daniel_headers).dig("withdraw", "line")
          withdraw(daniel_headers)
          assert_response :created, "Daniel couldn't withdraw: #{response.body}"
          assert_equal [ receives_cents, paid_on, "To be paid on #{sunday}" ],
                       response.parsed_body["withdrawals"].first.values_at("amount_cents", "paid_on", "line")
        end

        # Staff's Payouts page on Sun 20 Dec: the first is ready to send; the second waits for its Sunday.
        travel_to(t("2026-12-20 10:00")) do
          staff_open_payouts
          if paid_on == "2026-12-20"
            assert_match(/Daniel Reyes #{Regexp.escape(money)} .* Ready/, daniel_row("approve"))
          else
            assert_empty daniels("approve"), "money asked for after Saturday's deadline is on the list to send already"
            assert_match(/Daniel Reyes #{Regexp.escape(money)} .* #{sunday}/, daniel_row("coming"))
          end
        end
      end
    end
  end

  test "a payout that failed and is not sent again goes with the next Sunday's list" do
    with_payments do |fake|
      daniel_headers = auth(:daniel)
      lesson = book_and_charge(fake, daniel_headers)
      money = Copy.money(lesson.fee.coach_receives_cents(lesson.price_cents))
      id = travel_to(t("2026-12-18 10:30")) do
        withdraw(daniel_headers)
        assert_response :created
        response.parsed_body["withdrawals"].first["id"]
      end

      travel_to(t("2026-12-20 10:00")) do
        staff_open_payouts
        count, total = approve_form
        perform_enqueued_jobs { post approve_admin_payouts_path, params: { count: count, total_cents: total } }
      end
      first = Withdrawal.find(id).payouts.sole
      fake.payout_becomes(first.airwallex_id, "FAILED", failure_reason: BANK_SAYS)
      travel_to(t("2026-12-20 10:04")) { perform_enqueued_jobs { PayoutsJob.perform_now } }
      assert_equal "failed", Withdrawal.find(id).status

      # Nobody sends it again during the week. On Sun 27 Dec it is on the list with the others, and approving sends it.
      travel_to(t("2026-12-27 10:00")) do
        staff_open_payouts
        assert_match(/Daniel Reyes #{Regexp.escape(money)} .* Failed .*#{Regexp.escape(BANK_SAYS)}/, daniel_row("approve"))
        count, total = approve_form
        perform_enqueued_jobs { post approve_admin_payouts_path, params: { count: count, total_cents: total } }
      end
      second = Withdrawal.find(id).payouts.order(:created_at).last
      assert_not_equal first.id, second.id
      fake.payout_becomes(second.airwallex_id, "PAID")
      travel_to(t("2026-12-27 10:04")) { perform_enqueued_jobs { PayoutsJob.perform_now } }
      travel_to(t("2026-12-27 10:10")) do
        body = wallet(daniel_headers)
        assert_equal [ "paid", "Paid on Sun 27 Dec" ], body["withdrawals"].find { _1["id"] == id }.values_at("status", "line")
      end
    end
  end
end
