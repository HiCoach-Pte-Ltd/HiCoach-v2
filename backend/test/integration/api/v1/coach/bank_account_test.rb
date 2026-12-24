require "test_helper"

# The coach's bank account for payouts (spec, "Payouts and earnings", 9 Dec 2026): saved with
# Airwallex, with only Airwallex's id, the bank and the last 4 digits kept. Daniel has a DBS account
# ending 4321; Mei has none.
class CoachBankAccountApiTest < ActionDispatch::IntegrationTest
  def daniel = coach_profiles(:daniel)
  def mei = coach_profiles(:mei)

  def save(as, bank:, account_number:, account_name: "Tan Mei Ling")
    put "/api/v1/coach/bank_account", params: { bank: bank, account_number: account_number, account_name: account_name },
                                      headers: auth(as), as: :json
  end

  def refused(code, status = :unprocessable_entity)
    assert_response status
    assert_equal code, response.parsed_body.dig("error", "code")
    response.parsed_body.dig("error", "message")
  end

  test "GET /api/v1/coach/bank_account shows the bank and last 4 digits, and the banks to pick from" do
    with_payments do
      get "/api/v1/coach/bank_account", headers: auth(:daniel)
      assert_response :ok
      body = response.parsed_body
      assert_matches_example "coach_bank_account.json", body
      assert_equal({ "bank" => "dbs", "bank_name" => "DBS / POSB", "last4" => "4321", "line" => "DBS / POSB account ending 4321" },
                   body["bank_account"])
      assert body["can_save"]
      assert_equal Coach::BankAccountPage::KEPT_LINE, body["kept_line"]
      assert_equal 13, body["banks"].size
      assert_equal({ "code" => "dbs", "name" => "DBS / POSB", "digits" => [ 9, 10 ], "digits_line" => "9 or 10 digits" },
                   body["banks"].first)
      assert(body["banks"].none? { _1.key?("swift") })

      get "/api/v1/coach/bank_account", headers: auth(:other_coach)
      assert_nil response.parsed_body["bank_account"]
    end
  end

  test "where payments are off nothing can be saved" do
    get "/api/v1/coach/bank_account", headers: auth(:other_coach)
    assert_not response.parsed_body["can_save"]

    save :other_coach, bank: "ocbc", account_number: "5012345678"
    refused "payouts_off", :conflict
    assert_equal 0, mei.bank_accounts.count
  end

  test "a coach adds a bank account: the number goes to Airwallex and only its last 4 digits are kept" do
    with_payments do |fake|
      save :other_coach, bank: "ocbc", account_number: "501-234 5678", account_name: "  Tan  Mei Ling "
      assert_response :ok
      assert_equal "OCBC account ending 5678", response.parsed_body.dig("bank_account", "line")
      assert_not_includes response.body, "5012345678"

      account = mei.bank_accounts.current.sole
      assert_equal [ "ocbc", "5678" ], [ account.bank, account.last4 ]
      assert_equal({ swift_code: "OCBCSGSG", account_number: "5012345678", account_name: "Tan Mei Ling" },
                   fake.recipients.fetch(account.recipient_id))
      assert_not_includes account.attributes.values.map(&:to_s), "5012345678"
    end
  end

  test "replacing it removes the old one from Airwallex" do
    with_payments do |fake|
      save :daniel, bank: "posb_no_such", account_number: "123456789"
      refused "bank_unknown"

      save :daniel, bank: "dbs", account_number: "123456789", account_name: "Daniel Lim"
      assert_response :ok
      assert_equal "DBS / POSB account ending 6789", response.parsed_body.dig("bank_account", "line")
      assert_equal [ "ben_fixture_daniel" ], fake.deleted_recipients
      assert_equal [ "6789" ], daniel.bank_accounts.pluck(:last4)
    end
  end

  test "a coach whose bank account is replaced is emailed: the last 4 digits, when, and what to do if it wasn't them" do
    daniel.user.update!(reminder_emails_stopped_at: Time.current)
    with_payments do
      travel_to(t("2026-12-12 09:05")) do
        assert_no_enqueued_emails { save :daniel, bank: "dbs", account_number: "12345678" }
        save :daniel, bank: "uob", account_number: "9988776655", account_name: "Daniel Lim"
      end
    end
    perform_enqueued_jobs
    mail = ActionMailer::Base.deliveries.sole
    assert_equal [ [ daniel.user.email ], "Your HiCoach bank account was changed" ], [ mail.to, mail.subject ]
    [ mail.text_part, mail.html_part ].each do |part|
      words = CGI.unescapeHTML(ActionController::Base.helpers.strip_tags(part.body.to_s)).squish
      assert_includes words, "Hi Daniel, The bank account HiCoach pays you to was changed on Sat 12 Dec, 9:05 am, Singapore time. " \
                             "Your next payout goes to the account ending 6655 on Sun 20 Dec. If you did this, there is nothing to do. " \
                             "If it wasn't you, tell us at once: write to hello@hicoach.app, or message HiCoach on WhatsApp at +65 9737 5966."
      [ "8776655", "4321", "UOB", "Daniel Lim", "receive reminders" ].each { assert_not_includes words, _1 }
    end
  end

  test "replaced twice before the first email leaves: both are sent" do
    with_payments { %w[1234567890 9988776655].each { |number| save :daniel, bank: "uob", account_number: number } }
    perform_enqueued_jobs
    assert_equal %w[7890 6655], ActionMailer::Base.deliveries.map { _1.text_part.body.to_s[/account ending (\d+)/, 1] }
  end

  test "a change pressed again within 10 minutes sends one email, and a first account pressed again none" do
    with_payments do
      [ "09:00:00", "09:00:20", "09:09:59" ].each do |time|
        travel_to(t("2026-12-10 #{time}")) { %i[daniel other_coach].each { save _1, bank: "uob", account_number: "9988776655" } }
      end
      perform_enqueued_jobs
      mail = ActionMailer::Base.deliveries.sole
      assert_equal [ daniel.user.email ], mail.to
      assert_includes mail.text_part.body.to_s, "changed on Thu 10 Dec, 9:00 am, Singapore time. Your next payout goes to the account ending 6655 on Sun 20 Dec."

      travel_to(t("2026-12-10 09:11")) { assert_enqueued_emails(1) { save :daniel, bank: "uob", account_number: "9988776655" } }
    end
  end

  test "a first bank account replaces nothing, so nobody is emailed" do
    with_payments { assert_no_enqueued_emails { save :other_coach, bank: "ocbc", account_number: "5012345678" } }
    assert_response :ok
  end

  test "no email goes to an address HiCoach can't write to, such as a store reviewer's" do
    daniel.user.update!(email: "coach#{Emails::REVIEWERS}")
    with_payments { assert_no_enqueued_emails { save :daniel, bank: "uob", account_number: "9988776655" } }
    assert_response :ok
  end

  test "an email that can't be queued doesn't undo the new bank account" do
    with_payments do
      BankAccountMailer.stub(:replaced, ->(*) { raise "the queue is down" }) { save :daniel, bank: "uob", account_number: "1234567890" }
    end
    assert_response :ok
    assert_equal "7890", daniel.bank_accounts.current.sole.last4
  end

  test "an old one Airwallex couldn't remove just now is kept to remove later" do
    with_payments do |fake|
      fake.keep_recipients = true
      travel_to(t("2026-12-12 09:00")) { save :daniel, bank: "uob", account_number: "1234567890" }
      assert_response :ok
      assert_equal "UOB account ending 7890", daniel.bank_accounts.current.sole.line
      old = coach_bank_accounts(:daniel).reload
      assert_equal t("2026-12-12 09:00"), old.replaced_at
    end
  end

  # The coach is told it failed, but the account is saved, and the next payout goes to it.
  test "an account the database saved, with only its answer lost, keeps its place at Airwallex" do
    with_lock = CoachLock.method(:with)
    saved_but_unanswered = lambda do |coach, &block|
      with_lock.call(coach, &block)
      raise ActiveRecord::ConnectionFailed, "the database didn't answer in 35 seconds"
    end
    with_payments do |fake|
      CoachLock.stub(:with, saved_but_unanswered) do
        assert_raises(ActiveRecord::ConnectionFailed) { save :other_coach, bank: "uob", account_number: "1234567890" }
      end
      assert_equal [ mei.bank_accounts.current.sole.recipient_id ], fake.recipients.keys - fake.deleted_recipients
    end
  end

  test "an account that couldn't be saved leaves nothing at Airwallex" do
    with_payments do |fake|
      CoachLock.stub(:with, ->(*) { raise ActiveRecord::Deadlocked, "deadlock detected" }) do
        assert_raises(ActiveRecord::Deadlocked) { save :other_coach, bank: "uob", account_number: "1234567890" }
      end
      assert_empty fake.recipients.keys - fake.deleted_recipients
      assert_equal 1, fake.deleted_recipients.size
    end
  end

  test "details that can't be right are refused before anything is sent" do
    with_payments do |fake|
      save :other_coach, bank: "", account_number: "5012345678"
      assert_equal "Pick your bank from the list.", refused("bank_unknown")

      save :other_coach, bank: "dbs", account_number: "12345678"
      assert_equal "DBS / POSB account numbers have 9 or 10 digits.", refused("bank_account_number")
      save :other_coach, bank: "hsbc", account_number: "12345678901A"
      assert_equal "HSBC account numbers have 12 digits.", refused("bank_account_number")
      save :other_coach, bank: "dbs", account_number: ""
      refused "bank_account_number"

      save :other_coach, bank: "dbs", account_number: "123456789", account_name: " T "
      assert_equal "Type the name on the account, as your bank has it.", refused("bank_account_name")

      assert_empty fake.recipients
      assert_equal 0, mei.bank_accounts.count
    end
  end

  test "details Airwallex won't take are refused, and nothing is saved while it can't be reached" do
    with_payments do |fake|
      fake.refuse_recipient = true
      save :other_coach, bank: "dbs", account_number: "123456789"
      assert_match "weren't accepted", refused("bank_account_refused")

      fake.refuse_recipient = false
      fake.down = true
      save :other_coach, bank: "dbs", account_number: "123456789"
      refused "bank_account_unavailable", :service_unavailable
      assert_equal 0, mei.bank_accounts.count
    end
  end

  test "the account number and the name on the account are kept out of the logs" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    filtered = filter.filter("bank" => "dbs", "account_number" => "123456789", "account_name" => "Daniel Lim")
    assert_equal [ "dbs", "[FILTERED]", "[FILTERED]" ], filtered.values_at("bank", "account_number", "account_name")
  end

  test "the bank account is for coaches only" do
    get "/api/v1/coach/bank_account"
    assert_response :unauthorized
    get "/api/v1/coach/bank_account", headers: auth(:lisa)
    assert_response :forbidden
    with_payments do
      save :lisa, bank: "dbs", account_number: "123456789"
      assert_response :forbidden
    end
  end
end
