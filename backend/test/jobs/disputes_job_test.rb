require "test_helper"

# Airwallex's message that a dispute has moved on never arrived: the job asks (spec, "Chargebacks in the app").
class DisputesJobTest < ActiveSupport::TestCase
  setup do
    travel_to t("2026-12-12 08:45")
    @bank = Payments.gateway = Payments::Fake.new
    give_card(users(:sarah_koh))
    @lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-11 10:00"), ends_at: t("2026-12-11 11:00"))
    Payments::PlaceHold.new(@lesson, now: t("2026-12-10 10:00")).call
    @payment = Payments::Charge.new(@lesson, now: t("2026-12-11 11:02")).call
    @lesson.update!(status: "completed")
    at_the_bank("dst_1", "PRE_CHARGEBACK", "REQUIRES_RESPONSE")
    @dispute = Payments::Chargeback.new("dst_1", now: Time.current).call
  end
  teardown { Payments.gateway = nil }

  # What Airwallex says about it now. HiCoach isn't told.
  def at_the_bank(id, stage, status)
    @bank.dispute_becomes(id, intent_id: @payment.intent_id, stage: stage, status: status, amount_cents: 8000)
  end

  def off_the_wallet = @dispute.reload.coach_earnings.sum(:amount_cents)

  test "money the bank took back comes off the coach's wallet without a message, once, and goes back when the dispute is won" do
    DisputesJob.perform_now
    assert_equal 0, off_the_wallet

    at_the_bank("dst_1", "CHARGEBACK", "REQUIRES_RESPONSE")
    2.times { DisputesJob.perform_now }
    assert_equal [ "CHARGEBACK", -8000 ], [ @dispute.reload.stage, off_the_wallet ]
    assert_equal 1, Notification.where(user: @lesson.coach_profile.user, kind: "lesson_charge_disputed").count

    at_the_bank("dst_1", "CHARGEBACK", "WON")
    2.times { DisputesJob.perform_now }
    assert_equal [ "WON", 0 ], [ @dispute.reload.status, off_the_wallet ]
  end

  test "one that was won and is reopened without a message is found the next night, for 90 days" do
    at_the_bank("dst_1", "CHARGEBACK", "WON")
    DisputesJob.perform_now
    at_the_bank("dst_1", "CHARGEBACK", "REQUIRES_RESPONSE")
    DisputesJob.perform_now
    assert_equal [ "WON", 0 ], [ @dispute.reload.status, off_the_wallet ]

    travel_to t("2027-03-14 04:39")
    DisputesJob.perform_now
    assert_equal "WON", @dispute.reload.status

    travel_to t("2027-03-12 04:39")
    2.times { DisputesJob.perform_now }
    assert_equal [ "REQUIRES_RESPONSE", -8000 ], [ @dispute.reload.status, off_the_wallet ]
  end

  test "a dispute whose first message was lost is found within the hour, once" do
    CardDispute.delete_all
    at_the_bank("dst_1", "CHARGEBACK", "REQUIRES_RESPONSE")
    2.times { DisputesJob.perform_now }
    @dispute = CardDispute.sole
    assert_equal [ "dst_1", @payment, "CHARGEBACK", -8000 ], [ @dispute.airwallex_id, @dispute.card_payment, @dispute.stage, off_the_wallet ]
    assert_equal 1, Notification.where(user: @lesson.coach_profile.user, kind: "lesson_charge_disputed").count
  end

  test "one lost before HiCoach ever heard of it comes off the wallet too, and one of a payment that isn't HiCoach's is left alone" do
    CardDispute.delete_all
    at_the_bank("dst_1", "CHARGEBACK", "LOST")
    @bank.dispute_becomes("dst_2", intent_id: "int_elsewhere", stage: "CHARGEBACK", status: "REQUIRES_RESPONSE", amount_cents: 500)
    DisputesJob.perform_now
    @dispute = CardDispute.sole
    assert_equal [ "LOST", -8000 ], [ @dispute.status, off_the_wallet ]
  end

  test "it reads the last 3 days of the list every hour, and the last 90 after 4 am; without the list the known ones are still asked" do
    asked = []
    @bank.define_singleton_method(:disputes_changed_since) { |time| asked << time and raise Payments::Unavailable, "no list" }
    at_the_bank("dst_1", "CHARGEBACK", "REQUIRES_RESPONSE")
    DisputesJob.perform_now
    assert_equal(-8000, off_the_wallet)
    travel_to t("2026-12-13 04:39")
    DisputesJob.perform_now
    assert_equal [ t("2026-12-09 08:45"), t("2026-09-14 04:39") ], asked
  end

  test "an answer that can't be read is reported, and the disputes after it are still asked about" do
    CardDispute.create!(airwallex_id: "dst_0", card_payment: @payment, stage: "RFI", status: "REQUIRES_RESPONSE", amount_cents: 100,
                        opened_at: 1.day.ago)
    at_the_bank("dst_0", "", "")
    at_the_bank("dst_1", "CHARGEBACK", "REQUIRES_RESPONSE")
    assert_error_reported(ActiveRecord::RecordInvalid) { DisputesJob.perform_now }
    assert_equal(-8000, off_the_wallet)
  end

  test "one Airwallex doesn't answer for is left for the next run, and with payments off nothing is asked" do
    at_the_bank("dst_1", "CHARGEBACK", "REQUIRES_RESPONSE")
    @bank.down = true
    DisputesJob.perform_now
    assert_equal "PRE_CHARGEBACK", @dispute.reload.stage

    @bank.down = false
    Payments.gateway = nil
    DisputesJob.perform_now
    assert_equal "PRE_CHARGEBACK", @dispute.reload.stage
  end

  # Runs the job times times and returns the disputes it asked about. Airwallex says nothing about those in silent.
  def asked(silent, times: 1)
    ids = []
    answer = ->(id) { ids << id; silent.include?(id) ? raise(Payments::OutOfReach, "Net::ReadTimeout") : raise(Payments::Unavailable, "404") }
    @bank.stub(:dispute, answer) { times.times { DisputesJob.perform_now } }
    ids
  end

  test "while Airwallex is down a run asks about one dispute, and one it never answers about doesn't keep the others waiting" do
    all = [ "dst_1", *%w[dst_2 dst_3 dst_4].each do |id|
      CardDispute.create!(airwallex_id: id, card_payment: @payment, stage: "RFI", status: "REQUIRES_RESPONSE", amount_cents: 100, opened_at: 1.day.ago)
    end ]
    assert_equal 1, asked(all).size
    assert_equal all, asked([ "dst_1" ], times: 60).uniq.sort
    # One it can't be asked about alone (it answers, with a refusal) doesn't stop the run.
    assert_equal all, asked([]).sort
  end

  # What staff are told while Airwallex refuses to say anything about any dispute, at each of these times.
  def told_at(*times)
    refusal = ->(_id) { raise Payments::Unavailable.new("Airwallex answered 404 (not_found)", code: "not_found", status: 404) }
    capture_error_reports(DisputesJob::Refused) do
      @bank.stub(:dispute, refusal) { times.each { |at| ask_at(at) } }
    end
  end

  def ask_at(time)
    travel_to time
    DisputesJob.perform_now
  end

  def hourly(from, runs) = Array.new(runs) { from + _1.hours }

  test "one Airwallex refuses to say anything about for a day is told to staff once, and nothing about it changes" do
    from = t("2026-12-12 09:39")
    assert_empty told_at(*hourly(from, 23))
    report = told_at(*hourly(from + 23.hours, 48)).sole
    assert_equal "Airwallex refuses to say how 1 dispute stands: Airwallex answered 404 (not_found)", report.error.message
    assert_equal [ "dst_1" ], report.context[:disputes]
    assert_includes report.context[:what_it_means], "Look the dispute up by its id in Airwallex's web app"
    assert_equal [ "PRE_CHARGEBACK", 0 ], [ @dispute.reload.stage, off_the_wallet ]
  end

  test "an answer in between starts the day anew, and a later refusal is told again" do
    from = t("2026-12-12 09:39")
    told_at(*hourly(from, 20))
    travel_to(from + 20.hours) { DisputesJob.perform_now }
    assert_empty told_at(*hourly(from + 21.hours, 23))
    assert_equal 1, told_at(from + 44.hours).size
    travel_to(from + 45.hours) { DisputesJob.perform_now }
    assert_equal 1, told_at(*hourly(from + 46.hours, 30)).size
  end

  test "several refused are told in one line, and one that is over the second night" do
    at_the_bank("dst_1", "CHARGEBACK", "WON")
    DisputesJob.perform_now
    CardDispute.create!(airwallex_id: "dst_0", card_payment: @payment, stage: "RFI", status: "REQUIRES_RESPONSE", amount_cents: 100, opened_at: 1.day.ago)
    assert_empty told_at(t("2026-12-13 04:39"))
    report = told_at(t("2026-12-14 04:39"), t("2026-12-15 04:39")).sole
    assert_equal %w[dst_0 dst_1], report.context[:disputes]
    assert_match "2 disputes stand", report.error.message
  end

  test "while Airwallex can't be reached no dispute counts as refused" do
    @bank.down = true
    reports = capture_error_reports(DisputesJob::Refused) { hourly(t("2026-12-12 09:39"), 30).each { |at| ask_at(at) } }
    assert_empty reports
  end

  test "one Airwallex never answers about doesn't keep one HiCoach never heard of from being found" do
    at_the_bank("dst_2", "CHARGEBACK", "REQUIRES_RESPONSE")
    real = @bank.method(:dispute)
    @bank.stub(:dispute, ->(id) { id == "dst_1" ? raise(Payments::OutOfReach, "Net::ReadTimeout") : real.call(id) }) { DisputesJob.perform_now }
    assert_equal "CHARGEBACK", CardDispute.find_by!(airwallex_id: "dst_2").stage
  end

  # What staff are told while Airwallex refuses to give its list of disputes, at each of these times.
  def told_of_the_list_at(*times, refusal: Payments::Unavailable.new("Airwallex answered 403 (forbidden)", code: "forbidden", status: 403))
    capture_error_reports(DisputesJob::Refused) do
      @bank.stub(:disputes_changed_since, ->(_) { raise refusal }) { times.each { |at| ask_at(at) } }
    end
  end

  test "staff are told once when Airwallex refuses for a day to give its list of disputes, and the known ones are still asked about" do
    from = t("2026-12-12 09:39")
    assert_empty told_of_the_list_at(*hourly(from, 23))
    at_the_bank("dst_1", "CHARGEBACK", "REQUIRES_RESPONSE")
    report = told_of_the_list_at(*hourly(from + 23.hours, 48)).sole
    assert_equal "HiCoach can't read Airwallex's list of disputes: Airwallex answered 403 (forbidden)", report.error.message
    assert_includes report.context[:what_it_means], "Compare the disputes in Airwallex's web app with Disputes in the panel"
    assert_equal(-8000, off_the_wallet)
  end

  test "a list that comes in between starts the day anew, and a later refusal is told again" do
    from = t("2026-12-12 09:39")
    told_of_the_list_at(*hourly(from, 20))
    ask_at(from + 20.hours)
    assert_empty told_of_the_list_at(*hourly(from + 21.hours, 23))
    assert_equal 1, told_of_the_list_at(from + 44.hours).size
    ask_at(from + 45.hours)
    assert_equal 1, told_of_the_list_at(*hourly(from + 46.hours, 30)).size
  end

  test "the list and a dispute refused for the same day are told in one line" do
    refusal = ->(_) { raise Payments::Unavailable.new("Airwallex answered 403 (forbidden)", code: "forbidden", status: 403) }
    reports = capture_error_reports(DisputesJob::Refused) do
      @bank.stub(:disputes_changed_since, refusal) { @bank.stub(:dispute, refusal) { hourly(t("2026-12-12 09:39"), 30).each { |at| ask_at(at) } } }
    end
    assert_equal "HiCoach can't read Airwallex's list of disputes: Airwallex answered 403 (forbidden). " \
                 "Airwallex refuses to say how 1 dispute stands: Airwallex answered 403 (forbidden)", reports.sole.error.message
    assert_equal [ "dst_1" ], reports.sole.context[:disputes]
  end

  test "a dispute without an id in the list: the others are still recorded, and staff hear of it and of one refused for the same day" do
    at_the_bank("dst_2", "CHARGEBACK", "REQUIRES_RESPONSE")
    real = @bank.method(:dispute)
    refusal = ->(id) { id == "dst_1" ? raise(Payments::Unavailable.new("Airwallex answered 404 (not_found)", code: "not_found", status: 404)) : real.call(id) }
    reports = capture_error_reports do
      @bank.stub(:disputes_changed_since, [ nil, "dst_2" ]) { @bank.stub(:dispute, refusal) { hourly(t("2026-12-12 09:39"), 30).each { |at| ask_at(at) } } }
    end
    assert_equal "CHARGEBACK", CardDispute.find_by!(airwallex_id: "dst_2").stage
    assert_equal "HiCoach can't read Airwallex's list of disputes: a dispute in it has no id. " \
                 "Airwallex refuses to say how 1 dispute stands: Airwallex answered 404 (not_found)", reports.sole.error.message
  end

  # The email of a line can fail to come: staff get one an hour at most, for all lines together (docs/deploy/live.md).
  test "while it lasts, staff are told again after a week" do
    from = t("2026-12-12 09:39")
    every_6_hours = Array.new(4 * 16) { from + (_1 * 6).hours }
    assert_equal 3, told_at(*every_6_hours).size
    ask_at(from + 16.days)
    assert_equal 3, told_of_the_list_at(*every_6_hours.map { _1 + 17.days }).size
  end

  test "a list Airwallex can't be reached for isn't refused" do
    assert_empty told_of_the_list_at(*hourly(t("2026-12-12 09:39"), 30), refusal: Payments::OutOfReach.new("Net::ReadTimeout"))
  end

  # How the panel's Timed work page says the last run went, and the disputes it names after 3 hours.
  def timed_work
    page = Admin::TimedWork.new(now: Time.current)
    run = page.runs.find { _1.work == "Bank disputes" }
    [ (run.failed if run.failed_last?), page.failing.map(&:record) ]
  end

  test "the Timed work page counts a dispute Airwallex refuses, names it after 3 hours, and forgets it once Airwallex answers" do
    from = t("2026-12-12 09:39")
    told_at(from)
    assert_equal [ "1 of 1 dispute failed", [] ], timed_work
    told_at(from + 3.hours)
    assert_equal [ "1 of 1 dispute failed", [ @dispute ] ], timed_work
    ask_at(from + 4.hours)
    assert_equal [ nil, [] ], timed_work
  end

  test "the Timed work page says it when the list can't be read, and when an answer about a dispute can't be" do
    told_of_the_list_at(t("2026-12-12 09:39"))
    assert_equal "Part of the work stopped before it was done", timed_work.first.upcase_first
    at_the_bank("dst_1", "", "")
    capture_error_reports { ask_at(t("2026-12-12 10:39")) }
    assert_equal "1 of 1 dispute failed", timed_work.first
  end

  test "it runs every hour, on the live server and in development" do
    config = YAML.load_file(Rails.root.join("config/recurring.yml"))
    %w[production development].each do |env|
      task = config.fetch(env).values.find { _1["class"] == "DisputesJob" }
      due = Fugit.parse(task.fetch("schedule"))
      hours = (0...24 * 60).filter_map { |minute| (minute / 60) if due.match?(t("2026-12-15 00:00").utc + minute.minutes) }
      assert_equal (0..23).to_a, hours, env
    end
  end
end
