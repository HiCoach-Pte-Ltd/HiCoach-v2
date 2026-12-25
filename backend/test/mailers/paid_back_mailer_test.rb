require "test_helper"

# The email to a student whose unused package credit goes back because HiCoach removed the coach
# (Packages::PayBack; spec, "Small choices Joshua left to Claude", 18).
class PaidBackMailerTest < ActionMailer::TestCase
  include ActiveJob::TestHelper

  def daniel = coach_profiles(:daniel)
  def sarah = users(:sarah_koh)
  def now = t("2026-12-12 08:45")

  setup do
    @fake = Payments::Fake.new
    Payments.gateway = @fake
    StaffMember.create!(email: "nina@hicoach.app", user: users(:nina), approves_payouts: true)
    2.times { buy }
  end
  teardown { Payments.gateway = nil }

  def buy
    travel_to(t("2026-12-01 10:00")) do
      package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500, payout: "upfront")
      run = Packages::Buy.new(PackageLink.create!(coach_profile: daniel, package: package), sarah, now: Time.current)
      intent_id = run.start[:intent_id]
      @fake.approve(intent_id)
      run.finish(intent_id)
    end
  end

  def remove = travel_to(now) { Admin::CoachRemovals.remove(daniel, reason: "Left", by: users(:nina), now: now) }
  def notices = Notification.where(user: sarah, kind: "package_paid_back")

  test "one email with every package in it, and none when the pay-back runs again" do
    assert_emails(1) do
      perform_enqueued_jobs(only: SendEmailJob) { remove }
      travel_to(now + 1.minute) { Packages::PayBack.sweep(now: Time.current) }
    end
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ sarah.email ], mail.to
    assert_equal "Daniel is no longer on HiCoach", mail.subject
    [ mail.text_part, mail.html_part ].each do |part|
      text = CGI.unescapeHTML(part.body.to_s)
      assert_equal 1, text.scan("S$915.12 is going back to the card you paid with").size
      assert_includes text, "The same goes for your other package like it, for the same amount again."
    end
    assert notices.all?(&:emailed_at)
  end

  test "packages alike are said once, with an amount only when money goes back" do
    said = lambda do |count, cents|
      told = Array.new(count) do
        Notify.record(user: sarah, kind: "package_paid_back",
                      data: { coach_name: "Daniel Reyes", sport_name: "Tennis", minutes: 600, amount_cents: cents, method: "card" })
      end
      CGI.unescapeHTML(PaidBackMailer.paid_back(told).text_part.body.to_s)
    end
    assert_match(/your other 2 packages like it, for the same amount each\./, said.(3, 91_512))
    assert_match(/your other package like it\./, said.(2, 0))
  end

  test "money that waits for the bank says so in the email, and a second email says when it is sent" do
    bank = lambda do |status|
      @fake.dispute_becomes("dst_1", intent_id: PackagePurchase.order(:created_at).first.intent_id, stage: "RFI", status: status, amount_cents: 95_500)
      Payments::Chargeback.new("dst_1", now: Time.current).call
    end
    travel_to(now - 1.hour) { bank.("REQUIRES_RESPONSE") }
    assert_emails(1) { perform_enqueued_jobs(only: SendEmailJob) { remove } }
    text = ActionMailer::Base.deliveries.last.text_part.body.to_s
    assert_equal [ 1, 1 ], [ "is going back to the card", "It can't go back to your card while your bank looks at your dispute" ].map { text.scan(_1).size }

    travel_to(now + 1.day) do
      CardRefundsJob.perform_now
      bank.("REVERSED")
      Payments::SendRefund.again!(CardRefund.failed.sole, by: users(:nina))
      assert_emails(1) { perform_enqueued_jobs(only: SendEmailJob) { 2.times { CardRefundsJob.perform_now } } }
    end
    mail = ActionMailer::Base.deliveries.last
    assert_equal "Money for your credit with Daniel", mail.subject
    assert_includes mail.text_part.body.to_s, "S$915.12 for your 10 h of tennis credit with Daniel is going back to the card you paid with."
  end

  test "a person whose account is off gets the money back and no email" do
    sarah.update!(switched_off_at: now - 1.day)
    assert_no_enqueued_emails { remove }
    assert_equal 2, CardRefund.count
  end

  test "an email that can't be queued stops nothing, and the notice doesn't say one went" do
    failing = ->(*) { raise "queue is down" }
    PaidBackMailer.stub(:paid_back, failing) { remove }
    assert_equal 2, CardRefund.count
    assert_equal [ nil, nil ], notices.pluck(:emailed_at)
  end
end
