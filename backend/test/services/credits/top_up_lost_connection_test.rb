require "test_helper"
require "support/at_once"

# The connection to the database is lost just as Credits::TopUp has given the credit out (23 Dec 2026: Ann was told twice
# that her package renewed).
class TopUpLostConnectionTest < ActiveJob::TestCase
  include AtOnce

  # After the pass, before its savepoint is released: the next thing asked of the connection is the release.
  def hanging_up_after_the_pass
    real, lost = Credits::TopUp.method(:call), false
    Credits::TopUp.stub(:call, lambda { |whose|
      real.call(whose)
      next if lost

      lost = true
      pid = User.connection.select_value("SELECT pg_backend_pid()")
      on_its_own_connection { User.connection.execute("SELECT pg_terminate_backend(#{pid})") }.join
      wait_until("it is hung up") { gone?(pid) }
    }) { yield }
  ensure
    assert lost, "no credit was given out"
  end

  def gone?(pid)
    gone = nil
    on_its_own_connection { gone = User.connection.select_value("SELECT count(*) FROM pg_stat_activity WHERE pid = #{pid}").zero? }.join
    gone
  end

  test "while a package renews: nothing of the renewal is saved, and its next run tells Ann once" do
    a_weekly_lesson
    travel_to t("2027-01-12 09:00")
    ExtendSeriesJob.perform_now # A week more takes the package's last hour.
    first = PackagePurchase.sole
    assert_raises(ActiveRecord::ConnectionFailed) { hanging_up_after_the_pass { RenewPackageJob.perform_now(first.id) } }
    assert_equal [ 0, 0 ], [ PackagePurchase.paid.where.not(id: first.id).count, Notification.where(kind: "package_renewed").count ]

    travel 1.hour
    PackageCreditsJob.perform_now
    assert_equal [ 1, 1, 80_000 ], [ PackagePurchase.paid.where.not(id: first.id).count, Notification.where(kind: "package_renewed").count,
                                     PackagePurchase.paid.sum(:charged_cents) ]
  end

  test "once what freed the credit is saved: that never fails with it, and a job tries again" do
    batch = CreditBatch.create!(payer: @ann, coach_profile: @mia, sport: @tennis, source: "package", minutes: 60, added_at: now, expires_on: Date.new(2027, 12, 11))
    reports = capture_error_reports(ActiveRecord::ConnectionFailed) { hanging_up_after_the_pass { Credits::TopUp.soon(batch) } }
    assert_equal 1, reports.size
    assert_enqueued_with(job: TopUpCreditJob, args: [ batch ])
  end
end
